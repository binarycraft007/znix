{ pkgs
, zig
, kernel
, uboot
, tfa
, smokeOotModule
, rootfs
, patchedDeps
, buildZigZon
}:

let
  cDepsMeta = pkgs.lib.mapAttrsToList (name: drv: {
    inherit name;
    pname = drv.pname or name;
    version = drv.version or "unknown";
    license = if drv ? meta && drv.meta ? license then
      (drv.meta.license.spdxId or drv.meta.license.shortName or "NOASSERTION")
    else "NOASSERTION";
    description = drv.meta.description or "";
    nixPath = "${drv}";
  }) patchedDeps;

  cDepsJson = pkgs.writeText "c-deps-meta.json" (builtins.toJSON cDepsMeta);
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "znix-cra-sbom";
  version = "0.1.0";
  dontUnpack = true;
  dontFixup = true;

  nativeBuildInputs = [ pkgs.python3 ];

  exportReferencesGraph = [
    "kernel" kernel
    "uboot" uboot
    "tfa" tfa
    "smoke-oot" smokeOotModule
    "rootfs" rootfs
  ];

  buildPhase = ''
    python3 - <<'PY'
from datetime import datetime, timezone
import json
import os
import re

packages = []
relationships = []
seen = set()

root_id = "SPDXRef-znix-firmware"
packages.append({
    "SPDXID": root_id,
    "name": "znix-firmware",
    "versionInfo": "0.1.0",
    "downloadLocation": "NOASSERTION",
    "filesAnalyzed": False,
    "licenseConcluded": "NOASSERTION",
    "licenseDeclared": "NOASSERTION",
    "supplier": "Organization: znix",
})
relationships.append({
    "spdxElementId": "SPDXRef-DOCUMENT",
    "relationshipType": "DESCRIBES",
    "relatedSpdxElement": root_id,
})

def add_pkg(spdx_id, name, version, license_id, supplier, external_refs=None):
    if spdx_id in seen:
        return
    seen.add(spdx_id)
    pkg = {
        "SPDXID": spdx_id,
        "name": name,
        "versionInfo": version,
        "downloadLocation": "NOASSERTION",
        "filesAnalyzed": False,
        "licenseConcluded": license_id,
        "licenseDeclared": license_id,
        "supplier": supplier,
    }
    if external_refs:
        pkg["externalRefs"] = external_refs
    packages.append(pkg)
    relationships.append({
        "spdxElementId": root_id,
        "relationshipType": "CONTAINS",
        "relatedSpdxElement": spdx_id,
    })

# Core firmware components
add_pkg("SPDXRef-linux-clang", "linux-clang", "${kernel.version}", "GPL-2.0-only", "Organization: znix")
add_pkg("SPDXRef-uboot", "${uboot.pname}", "${uboot.version}", "GPL-2.0-or-later", "Organization: znix")
add_pkg("SPDXRef-tfa", "${tfa.pname}", "${tfa.version}", "BSD-3-Clause", "Organization: znix")
add_pkg("SPDXRef-smoke-oot", "smoke-oot", "0.1.0", "GPL-2.0-only", "Organization: znix")
add_pkg("SPDXRef-zig-musl", "zig-musl-runtime", "${zig.version}", "MIT", "Organization: Zig Software Foundation")

# Nix-patched C/Zig dependencies from nix/pkgs/*.nix
c_dep_names = set()
with open("${cDepsJson}") as f:
    c_deps = json.load(f)
for dep in c_deps:
    c_dep_names.add(dep["name"])
    add_pkg(
        f"SPDXRef-cdep-{dep['name']}",
        dep["name"],
        dep["version"],
        dep["license"],
        "Organization: Upstream / Nix-patched",
    )

# Parse build.zig.zon for any additional Zig dependencies not already in cDeps
with open("${buildZigZon}") as f:
    zon_text = f.read()
for m in re.finditer(r'\.([a-zA-Z0-9_]+)\s*=\s*\.\{\s*\.path\s*=\s*"([^"]+)"', zon_text):
    dep_name = m.group(1)
    if dep_name not in c_dep_names:
        add_pkg(f"SPDXRef-zon-{dep_name}", dep_name, "local", "NOASSERTION", "Organization: znix")

# Parse Nix exportReferencesGraph closure
for graph_name in ["kernel", "uboot", "tfa", "smoke-oot", "rootfs"]:
    if not os.path.exists(graph_name):
        continue
    with open(graph_name) as f:
        lines = [line.strip() for line in f if line.strip()]
    for line in lines:
        if line.startswith("/nix/store/"):
            base = os.path.basename(line)
            # strip 32-char nix hash + '-'
            drv_name = base[33:] if len(base) > 33 and base[32] == '-' else base
            safe_id = re.sub(r'[^a-zA-Z0-9.-]', '-', base)
            add_pkg(
                f"SPDXRef-nix-{safe_id}",
                drv_name,
                "nix-store",
                "NOASSERTION",
                "Organization: Nixpkgs",
            )

epoch = int(os.environ.get("SOURCE_DATE_EPOCH", "0"))
created_iso = datetime.fromtimestamp(epoch, tz=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

sbom = {
    "spdxVersion": "SPDX-2.3",
    "dataLicense": "CC0-1.0",
    "SPDXID": "SPDXRef-DOCUMENT",
    "name": "znix-lorawan-gmodg-firmware-sbom",
    "documentNamespace": "https://znix.local/spdx/znix-firmware-0.1.0",
    "documentDescribes": [root_id],
    "creationInfo": {
        "created": created_iso,
        "creators": ["Tool: znix-sbom-generator-0.1.0"],
    },
    "packages": packages,
    "relationships": relationships,
}

with open("sbom.spdx.json", "w") as f:
    json.dump(sbom, f, indent=2)
PY
  '';

  installPhase = ''
    mkdir -p "$out"
    cp sbom.spdx.json "$out/sbom.spdx.json"
  '';
}
