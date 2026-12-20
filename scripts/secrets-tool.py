#!/usr/bin/env python3
"""Declarative agenix secret generator, rotator, and rekey CLI."""

import argparse
import base64
import json
import os
import secrets as pysecrets
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SECRETS_DIR = ROOT / "secrets"
RULES_FILE = SECRETS_DIR / "agenix-rules.nix"


def nix_eval_json(args: list[str]) -> dict:
    cmd = [
        "nix",
        "--extra-experimental-features",
        "nix-command flakes",
        "eval",
        "--json",
        "--accept-flake-config",
        *args,
    ]
    res = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, check=True)
    return json.loads(res.stdout)


def load_rules() -> dict:
    return nix_eval_json(["--file", str(RULES_FILE)])


def load_flake_hosts() -> list[str]:
    return nix_eval_json([f".#nixosConfigurations", "--apply", "builtins.attrNames"])


def load_host_age_info(host: str) -> dict:
    expr = """
    cfg: {
      generators = builtins.mapAttrs (_: g: {
        inherit (g) file type length charset prefix suffix script packages stateful description;
      }) (cfg.config.age.generators or {});
      derived = builtins.mapAttrs (_: d: {
        inherit (d) salt len filter format path;
        version = toString d.version;
      }) (cfg.config.age.derived or {});
      secrets = builtins.mapAttrs (_: s: {
        file = toString s.file;
      }) (cfg.config.age.secrets or {});
    }
    """
    return nix_eval_json([f".#nixosConfigurations.{host}", "--apply", expr])


def collect_inventory():
    rules = load_rules()
    hosts = load_flake_hosts()
    generators: dict[str, tuple[str, dict]] = {}
    derived: dict[str, tuple[list[str], dict]] = {}
    referenced_age_files: set[str] = set()

    for host in hosts:
        info = load_host_age_info(host)
        for name, gen in info["generators"].items():
            rel = gen["file"]
            if rel in generators:
                existing_host, existing_gen = generators[rel]
                if existing_gen != gen:
                    raise RuntimeError(
                        f"Conflicting generator definitions for {rel} between {existing_host} and {host}"
                    )
            else:
                generators[rel] = (f"{host}:{name}", gen)
        for name, drv in info["derived"].items():
            if name in derived:
                derived[name][0].append(host)
            else:
                derived[name] = ([host], drv)
        for _, sec in info["secrets"].items():
            sfile = sec["file"]
            if "-secrets/" in sfile:
                rel = sfile.split("-secrets/", 1)[1]
            else:
                fpath = Path(sfile)
                try:
                    rel = str(fpath.relative_to(SECRETS_DIR))
                except ValueError:
                    rel = fpath.name
            referenced_age_files.add(rel)

    return rules, generators, derived, referenced_age_files


def expand_charset(spec: str) -> str:
    chars = []
    i = 0
    while i < len(spec):
        if i + 2 < len(spec) and spec[i + 1] == "-":
            start = ord(spec[i])
            end = ord(spec[i + 2])
            if start > end:
                raise ValueError(f"Invalid charset range {spec[i]}-{spec[i+2]}")
            chars.extend(chr(c) for c in range(start, end + 1))
            i += 3
        else:
            chars.append(spec[i])
            i += 1
    seen = set()
    out = []
    for ch in chars:
        if ch not in seen:
            seen.add(ch)
            out.append(ch)
    if not out:
        raise ValueError("Empty charset")
    return "".join(out)


def generate_plaintext(gen: dict) -> bytes:
    gtype = gen["type"]
    if gtype == "random":
        alphabet = expand_charset(gen["charset"])
        body = "".join(pysecrets.choice(alphabet) for _ in range(gen["length"]))
        text = f"{gen['prefix']}{body}{gen['suffix']}"
        return text.encode("utf-8")
    if gtype == "hex":
        body = pysecrets.token_hex(gen["length"])
        text = f"{gen['prefix']}{body}{gen['suffix']}"
        return text.encode("utf-8")
    if gtype == "base64":
        body = base64.b64encode(pysecrets.token_bytes(gen["length"])).decode("ascii")
        text = f"{gen['prefix']}{body}{gen['suffix']}"
        return text.encode("utf-8")
    if gtype == "script":
        with tempfile.TemporaryDirectory(prefix="age-gen-") as tmpdir:
            os.chmod(tmpdir, 0o700)
            out_file = Path(tmpdir) / "out"
            env = os.environ.copy()
            env["OUT_FILE"] = str(out_file)
            pkg_refs = [f"nixpkgs#{p}" for p in gen["packages"]]
            bash_cmd = ["bash", "-euo", "pipefail", "-c", gen["script"]]
            if pkg_refs:
                cmd = ["nix", "--extra-experimental-features", "nix-command flakes", "shell", *pkg_refs, "--command", *bash_cmd]
            else:
                cmd = bash_cmd
            subprocess.run(cmd, env=env, check=True)
            data = out_file.read_bytes()
            if gen["prefix"] or gen["suffix"]:
                data = gen["prefix"].encode("utf-8") + data + gen["suffix"].encode("utf-8")
            return data
    raise ValueError(f"Unsupported generator type: {gtype}")


def encrypt_age(plaintext: bytes, dest: Path, public_keys: list[str], armor: bool):
    dest.parent.mkdir(parents=True, exist_ok=True)
    cmd = ["age", "--encrypt"]
    if armor:
        cmd.append("--armor")
    for key in public_keys:
        cmd.extend(["--recipient", key])

    fd, tmp_path = tempfile.mkstemp(prefix=".tmp-", dir=dest.parent)
    os.close(fd)
    try:
        subprocess.run([*cmd, "--output", tmp_path], input=plaintext, check=True)
        os.chmod(tmp_path, 0o644)
        os.replace(tmp_path, dest)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise


def find_identities(extra: list[str]) -> list[str]:
    identities = list(extra)
    for key_file in sorted(SECRETS_DIR.glob("*.key")):
        identities.append(str(key_file))
    return identities


def decrypt_age(src: Path, identities: list[str]) -> bytes:
    if not identities:
        raise RuntimeError("No identity files found (secrets/*.key or --identity)")
    cmd = ["age", "--decrypt"]
    for ident in identities:
        cmd.extend(["--identity", ident])
    cmd.append(str(src))
    res = subprocess.run(cmd, capture_output=True, check=True)
    return res.stdout


def cmd_list(_args):
    rules, generators, derived, referenced = collect_inventory()

    print(f"=== On-host derived secrets ({len(derived)}, 0 .age files in git) ===")
    for name in sorted(derived):
        hosts, drv = derived[name]
        print(f"  {name:<35} format={drv['format']:<8} v={drv['version']:<4} hosts={','.join(hosts)}")

    print(f"\n=== Offline-generated secrets ({len(generators)}) ===")
    for rel in sorted(generators):
        label, gen = generators[rel]
        exists = (SECRETS_DIR / rel).exists()
        state = "stateful" if gen["stateful"] else "rotatable"
        status = "present" if exists else "MISSING"
        print(f"  {rel:<40} [{status:<7}] ({state:<9}, {gen['type']}) {gen['description']}")

    manual = sorted(k for k in rules if k not in generators)
    print(f"\n=== Manual .age secrets ({len(manual)}) ===")
    for rel in manual:
        exists = (SECRETS_DIR / rel).exists()
        ref_tag = "" if rel in referenced else " [unreferenced]"
        status = "present" if exists else "MISSING"
        print(f"  {rel:<40} [{status:<7}]{ref_tag}")

    actual_age = sorted(str(p.relative_to(SECRETS_DIR)) for p in SECRETS_DIR.rglob("*.age"))
    orphans = [p for p in actual_age if p not in rules]
    if orphans:
        print(f"\n=== Orphaned .age files not in agenix-rules.nix ({len(orphans)}) ===")
        for rel in orphans:
            print(f"  {rel}")


def cmd_generate(args):
    rules, generators, _, _ = collect_inventory()
    missing_rules = [rel for rel in generators if rel not in rules]
    if missing_rules:
        raise RuntimeError(f"Generated secrets missing from secrets/agenix-rules.nix: {missing_rules}")

    created = 0
    for rel in sorted(generators):
        dest = SECRETS_DIR / rel
        if dest.exists():
            continue
        _, gen = generators[rel]
        if args.dry_run:
            print(f"[dry-run] Would generate {rel} ({gen['type']})")
        else:
            plaintext = generate_plaintext(gen)
            encrypt_age(plaintext, dest, rules[rel]["publicKeys"], rules[rel].get("armor", True))
            print(f"Generated {rel}")
        created += 1

    if created == 0:
        print("All declared generated secrets already exist.")


def cmd_rotate(args):
    rules, generators, _, _ = collect_inventory()

    if args.all:
        targets = sorted(
            rel
            for rel, (_, gen) in generators.items()
            if args.include_stateful or not gen["stateful"]
        )
    else:
        if not args.names:
            raise SystemExit("Specify secret path(s) to rotate or pass --all.")
        targets = []
        for n in args.names:
            rel = n if n.endswith(".age") else f"{n}.age"
            if rel not in generators:
                matches = [k for k in generators if k.endswith(f"/{rel}") or k == rel]
                if len(matches) == 1:
                    rel = matches[0]
                else:
                    raise SystemExit(f"Unknown generated secret '{n}'. Available: {sorted(generators)}")
            targets.append(rel)

    for rel in targets:
        _, gen = generators[rel]
        if gen["stateful"] and not args.include_stateful and args.all:
            continue
        if rel not in rules:
            raise RuntimeError(f"{rel} is missing from secrets/agenix-rules.nix")
        dest = SECRETS_DIR / rel
        if args.dry_run:
            print(f"[dry-run] Would rotate {rel} ({'stateful' if gen['stateful'] else 'rotatable'})")
        else:
            plaintext = generate_plaintext(gen)
            encrypt_age(plaintext, dest, rules[rel]["publicKeys"], rules[rel].get("armor", True))
            print(f"Rotated {rel}")


def cmd_rekey(args):
    rules = load_rules()
    identities = find_identities(args.identity)

    rekeyed = 0
    for rel in sorted(rules):
        src = SECRETS_DIR / rel
        if not src.exists():
            print(f"Skipping missing file {rel}", file=sys.stderr)
            continue
        rule = rules[rel]
        if args.dry_run:
            print(f"[dry-run] Would rekey {rel} for {len(rule['publicKeys'])} recipient(s)")
        else:
            plaintext = decrypt_age(src, identities)
            encrypt_age(plaintext, src, rule["publicKeys"], rule.get("armor", True))
            print(f"Rekeyed {rel}")
        rekeyed += 1

    print(f"Processed {rekeyed} secret file(s).")


def main():
    parser = argparse.ArgumentParser(description="Manage declarative agenix secrets.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_list = sub.add_parser("list", help="List derived, generated, and manual secrets.")
    p_list.set_defaults(func=cmd_list)

    p_gen = sub.add_parser("generate", help="Idempotently generate missing secrets.")
    p_gen.add_argument("--dry-run", action="store_true")
    p_gen.set_defaults(func=cmd_generate)

    p_rot = sub.add_parser("rotate", help="Rotate generated .age secrets.")
    p_rot.add_argument("names", nargs="*", help="Secret paths relative to secrets/ (with or without .age).")
    p_rot.add_argument("--all", action="store_true", help="Rotate all non-stateful generated secrets.")
    p_rot.add_argument("--include-stateful", action="store_true", help="Include stateful secrets when using --all.")
    p_rot.add_argument("--dry-run", action="store_true")
    p_rot.set_defaults(func=cmd_rotate)

    p_rek = sub.add_parser("rekey", help="Decrypt and re-encrypt all .age files for current recipients.")
    p_rek.add_argument("--identity", action="append", default=[], help="Extra age identity file(s).")
    p_rek.add_argument("--dry-run", action="store_true")
    p_rek.set_defaults(func=cmd_rekey)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
