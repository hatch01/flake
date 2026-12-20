{
  config,
  lib,
  pkgs,
  mkSecrets,
  ...
}:
let
  inherit (lib)
    mkIf
    mkOption
    types
    ;

  cfg = config.age.derived;

  sourceType = types.either (types.submodule {
    options = {
      age = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Name of an agenix secret in config.age.secrets";
      };
      derived = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Name of another derived secret in config.age.derived";
      };
    };
  }) types.path;

  hasAge = src: builtins.isAttrs src && (src.age or null) != null;
  hasDerived = src: builtins.isAttrs src && (src.derived or null) != null;

  resolveSourcePath =
    src:
    if src == null then
      null
    else if builtins.isPath src || builtins.isString src then
      toString src
    else if hasAge src then
      config.age.secrets.${src.age}.path
    else
      cfg.${src.derived}.path;

  resolveSourceTrigger =
    src:
    if src == null then
      "null"
    else if builtins.isPath src || builtins.isString src then
      toString src
    else if hasAge src then
      toString config.age.secrets.${src.age}.file
    else
      cfg.${src.derived}.restartTrigger;

  isMasterSeedRef = src: hasAge src && src.age == "server/masterSeed";

  usesMasterSeed = lib.any (
    entry: isMasterSeedRef entry.source || lib.any isMasterSeedRef (lib.attrValues entry.sources)
  ) (lib.attrValues cfg);

  derivedSubmodule =
    self:
    let
      inherit (self.config._module.args) name;
    in
    {
      options = {
        source = mkOption {
          type = types.nullOr sourceType;
          default = {
            age = "server/masterSeed";
          };
          description = "Master secret source for KDF derivation, or null if only wrapping `sources`.";
        };
        sources = mkOption {
          type = types.attrsOf sourceType;
          default = { };
          description = "Additional named secret sources exposed to templates (@name@) and scripts (SOURCE_NAME).";
        };
        salt = mkOption {
          type = types.str;
          default = name;
          description = "Domain-separation salt for HMAC-SHA512 KDF.";
        };
        version = mkOption {
          type = types.either types.int types.str;
          default = 1;
          description = "Bump this value to rotate the derived secret without touching the master seed.";
        };
        len = mkOption {
          type = types.ints.positive;
          default = 48;
          description = "Character length of the derived secret.";
        };
        filter = mkOption {
          type = types.str;
          default = "A-Za-z0-9";
          description = "Character set specification (supports ranges like A-Za-z0-9 or a-f0-9).";
        };
        format = mkOption {
          type = types.enum [
            "raw"
            "template"
            "script"
          ];
          default = "raw";
          description = "Output rendering mode.";
        };
        template = mkOption {
          type = types.str;
          default = "@SECRET@";
          description = "Template string supporting @SECRET@, @JSON:SECRET@, @B64:SECRET@, and @<source>@ variants.";
        };
        script = mkOption {
          type = types.str;
          default = "";
          description = "Bash script for format = 'script'. Receives SECRET_FILE, OUT_FILE, and SOURCE_<KEY>.";
        };
        runtimeInputs = mkOption {
          type = types.listOf types.package;
          default = [ ];
          description = "Packages added to PATH when format = 'script'.";
        };
        mode = mkOption {
          type = types.str;
          default = "0400";
          description = "File permissions mode for the derived secret.";
        };
        owner = mkOption {
          type = types.str;
          default = "root";
          description = "Owner user name for the derived secret.";
        };
        group = mkOption {
          type = types.str;
          default = "root";
          description = "Owner group name for the derived secret.";
        };
        path = mkOption {
          type = types.str;
          readOnly = true;
          default = "/run/agenix-derived/${name}";
          description = "Runtime path of the derived secret.";
        };
        restartTrigger = mkOption {
          type = types.str;
          readOnly = true;
          description = "Deterministic content/dependency hash to trigger systemd service restarts on rotation.";
        };
      };

      config = {
        restartTrigger = builtins.hashString "sha256" (
          builtins.toJSON {
            inherit name;
            inherit (self.config)
              salt
              len
              filter
              format
              template
              script
              mode
              owner
              group
              ;
            version = toString self.config.version;
            sourceTrigger = resolveSourceTrigger self.config.source;
            sourcesTrigger = lib.mapAttrs (_: resolveSourceTrigger) self.config.sources;
          }
        );
      };
    };

  deriveRunner = pkgs.writeScript "age-derive-runner" ''
    #!${lib.getExe pkgs.python3}
    import base64
    import hashlib
    import hmac
    import json
    import os
    import re
    import shutil
    import subprocess
    import sys
    import tempfile

    BASE_DIR = "/run/agenix-derived"


    def expand_filter(spec: str) -> str:
        chars = []
        i = 0
        while i < len(spec):
            if i + 2 < len(spec) and spec[i + 1] == "-":
                start = ord(spec[i])
                end = ord(spec[i + 2])
                if start > end:
                    raise ValueError(f"Invalid filter range {spec[i]}-{spec[i+2]}")
                chars.extend(chr(c) for c in range(start, end + 1))
                i += 3
            else:
                chars.append(spec[i])
                i += 1
        # Deduplicate while preserving deterministic order
        seen = set()
        out = []
        for ch in chars:
            if ch not in seen:
                seen.add(ch)
                out.append(ch)
        if not out:
            raise ValueError("Empty filter alphabet")
        return "".join(out)


    def derive_secret(master_bytes: bytes, salt: str, version: str, length: int, filter_spec: str) -> str:
        alphabet = expand_filter(filter_spec)
        alpha_len = len(alphabet)
        if alpha_len > 256:
            raise ValueError(f"Filter alphabet too large ({alpha_len} > 256)")
        limit = (256 // alpha_len) * alpha_len
        out = []
        counter = 0
        while len(out) < length:
            msg = f"age-derived:v1:{salt}:{version}:{counter}".encode("utf-8")
            digest = hmac.new(master_bytes, msg, hashlib.sha512).digest()
            for b in digest:
                if b < limit:
                    out.append(alphabet[b % alpha_len])
                    if len(out) == length:
                        break
            counter += 1
        return "".join(out)


    def read_secret_text(path: str) -> str:
        with open(path, "r", encoding="utf-8") as f:
            return f.read().rstrip("\r\n")


    def render_template(template: str, values: dict[str, str]) -> str:
        def repl(match: re.Match) -> str:
            kind = match.group(1)
            key = match.group(2)
            if key not in values:
                raise KeyError(f"Unknown template placeholder @{match.group(0)}@")
            val = values[key]
            if kind == "JSON:":
                return json.dumps(val)[1:-1]
            if kind == "B64:":
                return base64.b64encode(val.encode("utf-8")).decode("ascii")
            return val

        return re.sub(r"@(JSON:|B64:)?([A-Za-z0-9_./-]+)@", repl, template)


    def topo_sort(manifest: dict) -> list[str]:
        visited = set()
        visiting = set()
        order = []

        def dfs(name: str):
            if name in visited:
                return
            if name in visiting:
                raise RuntimeError(f"Cyclic dependency in age.derived involving {name}")
            visiting.add(name)
            entry = manifest[name]
            for dep in entry["deps"]:
                dfs(dep)
            visiting.remove(name)
            visited.add(name)
            order.append(name)

        for name in sorted(manifest.keys()):
            dfs(name)
        return order


    def ensure_parent_dirs(path: str):
        rel = os.path.relpath(os.path.dirname(path), BASE_DIR)
        cur = BASE_DIR
        os.makedirs(cur, mode=0o751, exist_ok=True)
        os.chmod(cur, 0o751)
        shutil.chown(cur, user="root", group="root")
        if rel != ".":
            for part in rel.split(os.sep):
                cur = os.path.join(cur, part)
                os.makedirs(cur, mode=0o751, exist_ok=True)
                os.chmod(cur, 0o751)
                shutil.chown(cur, user="root", group="root")


    def write_atomic(path: str, data: bytes, mode_str: str, owner: str, group: str):
        ensure_parent_dirs(path)
        parent = os.path.dirname(path)
        mode = int(mode_str, 8)
        fd, tmp_path = tempfile.mkstemp(prefix=".tmp-", dir=parent)
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(data)
            os.chmod(tmp_path, mode)
            shutil.chown(tmp_path, user=owner, group=group)
            os.replace(tmp_path, path)
        except Exception:
            if os.path.exists(tmp_path):
                os.unlink(tmp_path)
            raise


    def main():
        os.umask(0o077)
        with open(sys.argv[1], "r", encoding="utf-8") as f:
            manifest = json.load(f)

        os.makedirs(BASE_DIR, mode=0o751, exist_ok=True)
        os.chmod(BASE_DIR, 0o751)
        shutil.chown(BASE_DIR, user="root", group="root")

        order = topo_sort(manifest)
        expected_paths = set()

        for name in order:
            entry = manifest[name]
            out_path = entry["path"]
            expected_paths.add(out_path)

            secret_val = None
            if entry["sourcePath"] is not None:
                with open(entry["sourcePath"], "rb") as sf:
                    master_bytes = sf.read().rstrip(b"\r\n")
                secret_val = derive_secret(
                    master_bytes,
                    entry["salt"],
                    str(entry["version"]),
                    int(entry["len"]),
                    entry["filter"],
                )

            fmt = entry["format"]
            if fmt == "raw":
                if secret_val is None:
                    raise ValueError(f"age.derived.{name}: format='raw' requires non-null source")
                output_bytes = secret_val.encode("utf-8")
            elif fmt == "template":
                values = {k: read_secret_text(p) for k, p in entry["sourcesPaths"].items()}
                if secret_val is not None:
                    values["SECRET"] = secret_val
                rendered = render_template(entry["template"], values)
                output_bytes = rendered.encode("utf-8")
            elif fmt == "script":
                with tempfile.TemporaryDirectory(prefix="age-derive-") as tmpdir:
                    os.chmod(tmpdir, 0o700)
                    secret_file = os.path.join(tmpdir, "secret")
                    out_file = os.path.join(tmpdir, "out")
                    if secret_val is not None:
                        with open(secret_file, "w", encoding="utf-8") as sf:
                            sf.write(secret_val)
                    else:
                        open(secret_file, "w", encoding="utf-8").close()

                    env = os.environ.copy()
                    env["SECRET_FILE"] = secret_file
                    env["OUT_FILE"] = out_file
                    if entry["extraPath"]:
                        env["PATH"] = entry["extraPath"] + ":" + env.get("PATH", "")
                    for k, p in entry["sourcesPaths"].items():
                        env[f"SOURCE_{k.upper()}"] = p

                    subprocess.run(
                        ["${lib.getExe pkgs.bash}", "-euo", "pipefail", "-c", entry["script"]],
                        env=env,
                        check=True,
                    )
                    with open(out_file, "rb") as of:
                        output_bytes = of.read()
            else:
                raise ValueError(f"Unknown format: {fmt}")

            write_atomic(out_path, output_bytes, entry["mode"], entry["owner"], entry["group"])

        # Remove stale files no longer declared
        for root, dirs, files in os.walk(BASE_DIR, topdown=False):
            for fname in files:
                fpath = os.path.join(root, fname)
                if fpath not in expected_paths:
                    os.unlink(fpath)
            for dname in dirs:
                dpath = os.path.join(root, dname)
                if not os.listdir(dpath):
                    os.rmdir(dpath)


    if __name__ == "__main__":
        main()
  '';

  manifest = lib.mapAttrs (
    _: entry:
    let
      deps =
        lib.optional (hasDerived entry.source) entry.source.derived
        ++ lib.concatMap (s: lib.optional (hasDerived s) s.derived) (lib.attrValues entry.sources);
    in
    {
      inherit (entry)
        salt
        len
        filter
        format
        template
        script
        mode
        owner
        group
        path
        ;
      version = toString entry.version;
      sourcePath = resolveSourcePath entry.source;
      sourcesPaths = lib.mapAttrs (_: resolveSourcePath) entry.sources;
      extraPath = lib.makeBinPath entry.runtimeInputs;
      inherit deps;
    }
  ) cfg;

  manifestFile = pkgs.writeText "age-derived-manifest.json" (builtins.toJSON manifest);
in
{
  options.age.derived = mkOption {
    type = types.attrsOf (types.submodule derivedSubmodule);
    default = { };
    description = "Secrets deterministically derived on-host from master/source secrets during activation.";
  };

  config = mkIf (cfg != { }) {
    age.secrets = mkIf usesMasterSeed (mkSecrets {
      "server/masterSeed" = {
        root = true;
      };
    });

    assertions = lib.flatten (
      lib.mapAttrsToList (
        name: entry:
        [
          {
            assertion = entry.len > 0 && builtins.stringLength entry.filter > 0;
            message = "age.derived.${name}: len must be > 0 and filter must be non-empty.";
          }
          {
            assertion = entry.format != "raw" || entry.source != null;
            message = "age.derived.${name}: format = 'raw' requires a non-null source.";
          }
          {
            assertion = entry.format != "script" || entry.script != "";
            message = "age.derived.${name}: format = 'script' requires a non-empty script.";
          }
        ]
        ++ lib.optional (builtins.isAttrs entry.source) {
          assertion = (hasAge entry.source) != (hasDerived entry.source);
          message = "age.derived.${name}: source must set exactly one of 'age' or 'derived'.";
        }
        ++ lib.optional (hasAge entry.source) {
          assertion = config.age.secrets ? ${entry.source.age};
          message = "age.derived.${name}: source.age '${entry.source.age}' does not exist in config.age.secrets.";
        }
        ++ lib.optional (hasDerived entry.source) {
          assertion = cfg ? ${entry.source.derived};
          message = "age.derived.${name}: source.derived '${entry.source.derived}' does not exist in config.age.derived.";
        }
        ++ lib.mapAttrsToList (
          srcName: src:
          if builtins.isAttrs src then
            if (hasAge src) == (hasDerived src) then
              {
                assertion = false;
                message = "age.derived.${name}: sources.${srcName} must set exactly one of 'age' or 'derived'.";
              }
            else if hasAge src then
              {
                assertion = config.age.secrets ? ${src.age};
                message = "age.derived.${name}: sources.${srcName}.age '${src.age}' does not exist in config.age.secrets.";
              }
            else
              {
                assertion = cfg ? ${src.derived};
                message = "age.derived.${name}: sources.${srcName}.derived '${src.derived}' does not exist in config.age.derived.";
              }
          else
            {
              assertion = true;
              message = "";
            }
        ) entry.sources
      ) cfg
    );

    system.activationScripts.age-derive = {
      deps = [
        "agenix"
        "agenixChown"
        "users"
        "groups"
      ];
      text = ''
        ${deriveRunner} ${manifestFile}
      '';
    };
  };
}
