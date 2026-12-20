#!/usr/bin/env python3
"""Sign and notarize catalog executables after a reviewed main build.

Pull-request jobs never run this. It needs a Developer ID Application identity and a notary key.
Re-signing changes bytes, so catalog hashes are rewritten from the signed files.
"""
import hashlib, json, os, pathlib, subprocess, sys, tempfile, zipfile

TEAM = "VV9X83PAA6"
root = pathlib.Path(__file__).resolve().parent.parent
dist = root / "dist"
catalog_path = dist / "catalog.json"


def run(command, **kwargs):
    subprocess.run(command, check=True, **kwargs)


def identity():
    value = os.environ.get("LEDGE_RELEASE_IDENTITY", "").strip()
    if not value:
        raise SystemExit("LEDGE_RELEASE_IDENTITY must name a Developer ID Application identity")
    found = subprocess.check_output(["security", "find-identity", "-v", "-p", "codesigning"], text=True)
    matched = [line for line in found.splitlines() if value in line and "Developer ID Application:" in line]
    if not matched:
        raise SystemExit("LEDGE_RELEASE_IDENTITY isn't a Developer ID Application identity in the keychain")
    return value


def already_signed(binary, addon_id):
    info = subprocess.run(["codesign", "-dv", "--verbose=2", str(binary)], capture_output=True, text=True)
    text = info.stderr + info.stdout
    return (
        info.returncode == 0
        and f"TeamIdentifier={TEAM}" in text
        and f"Identifier=app.ledge.addon.{addon_id}" in text
        and "runtime" in text
        and "Signature=adhoc" not in text
    )


def record(path):
    data = path.read_bytes()
    assert len(data) <= 32 * 1024 * 1024
    return hashlib.sha256(data).hexdigest()


def notarize(binaries):
    key = os.environ.get("NOTARY_KEY_PATH", "")
    key_id = os.environ.get("NOTARY_KEY_ID", "")
    issuer = os.environ.get("NOTARY_ISSUER_ID", "")
    if not (key and key_id and issuer):
        raise SystemExit("Notarizing needs NOTARY_KEY_PATH, NOTARY_KEY_ID and NOTARY_ISSUER_ID")
    with tempfile.TemporaryDirectory() as folder:
        archive = pathlib.Path(folder) / "addons.zip"
        with zipfile.ZipFile(archive, "w") as zipped:
            for binary in binaries:
                zipped.write(binary, binary.name)
        result = subprocess.check_output([
            "xcrun", "notarytool", "submit", str(archive),
            "--key", key, "--key-id", key_id, "--issuer", issuer, "--wait",
        ], text=True)
        print(result)
        if "status: Accepted" not in result:
            raise SystemExit("Notarization was not accepted")


def main():
    catalog = json.loads(catalog_path.read_text())
    signer = identity()
    signed = []
    for entry in catalog["entries"]:
        addon_id = entry["id"]
        binary = dist / f"{addon_id}.binary"
        if not binary.is_file():
            raise SystemExit(f"Missing {binary.name}")
        if not already_signed(binary, addon_id):
            run([
                "codesign", "--force", "--sign", signer, "--timestamp", "--options", "runtime",
                "-i", f"app.ledge.addon.{addon_id}", str(binary),
            ])
        run(["codesign", "--verify", "--strict", str(binary)])
        entry["files"]["executable"]["sha256"] = record(binary)
        signed.append(binary)
    if not signed:
        raise SystemExit("Catalog has no executables to sign")
    notarize(signed)
    catalog_path.write_text(json.dumps(catalog, indent=2) + "\n")
    print(f"Signed and notarized {len(signed)} catalog executables")


if __name__ == "__main__":
    main()
