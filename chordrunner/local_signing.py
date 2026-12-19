"""Opt-in local code signing. Builds can read a pin but never create a key."""
from pathlib import Path
import os
import re
import secrets
import subprocess
import sys
import tempfile

PIN = Path.home() / ".config/chordrunner/signing-identity"
NAME = "ChordRunner Local Development"


def fingerprint(value):
    if not re.fullmatch("[0-9a-fA-F]{40}", value):
        raise SystemExit("Expected a 40-digit Keychain certificate fingerprint.")
    return value.upper()


def identities():
    # Include self-signed identities. codesign is the final authority on usability.
    listing = subprocess.check_output(["/usr/bin/security", "find-identity", "-p", "codesigning"], text=True)
    return {key.upper(): name for key, name in
            re.findall(r'^\s*\d+\) ([0-9a-fA-F]{40}) "([^"]+)"', listing, re.M)}


def pinned():
    try:
        key = fingerprint(PIN.read_text().strip())
    except FileNotFoundError:
        if PIN.is_symlink():
            raise SystemExit("Cannot read the ChordRunner signing identity.")
        return None
    if key not in identities():
        raise SystemExit("The saved ChordRunner identity is unavailable. Unlock or restore its Keychain before building.")
    return key


def resolve():
    # An implicit ad hoc parent can leave macOS with a one-build requirement
    # even after uninstall. Key creation must still be an explicit decision.
    key = pinned()
    if not key:
        raise SystemExit("Choose a reusable signing identity with ./bin/chordrunner setup-signing "
                         "before building a local installer.")
    return key


def generate(folder):
    # The only private file is encrypted in a private temporary directory.
    # Never put the passphrase in argv, the environment or the build folder.
    password = secrets.token_hex(32).encode() + b"\n"
    key, cert = folder / "key.pem", folder / "cert.pem"
    openssl = "/usr/bin/openssl"
    subprocess.run([openssl, "req", "-new", "-x509", "-newkey", "rsa:3072", "-sha256",
                    "-days", "1095", "-subj", "/CN=" + NAME, "-keyout", key, "-out", cert,
                    "-passout", "stdin", "-addext", "basicConstraints=critical,CA:FALSE",
                    "-addext", "keyUsage=critical,digitalSignature", "-addext", "extendedKeyUsage=codeSigning"],
                   input=password, check=True)
    archive = subprocess.check_output([openssl, "pkcs12", "-export", "-inkey", key, "-in", cert,
                                       "-passin", "stdin", "-passout", "stdin", "-name", NAME],
                                      input=password * 2)
    digest = subprocess.check_output([openssl, "x509", "-in", cert, "-noout", "-fingerprint", "-sha1"],
                                     text=True)
    return fingerprint(digest.strip().split("=")[-1].replace(":", "")), password + archive


def verify_signer(folder, key):
    # Require different payloads to have the same designated requirement.
    requirements = []
    for value in (0, 1):
        binary = folder / f"probe{value}"
        subprocess.run(["/usr/bin/xcrun", "clang", "-x", "c", "-", "-o", binary], check=True,
                       input=f"int main(void) {{ return {value}; }}".encode())
        subprocess.run(["/usr/bin/codesign", "--force", "--sign", key, "--identifier",
                        "local.chordrunner.probe", "--options", "runtime", binary], check=True)
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", binary], check=True)
        text = subprocess.check_output(["/usr/bin/codesign", "-d", "-r-", binary],
                                       stderr=subprocess.STDOUT, text=True)
        requirements.append(next((s for s in text.splitlines() if s.startswith("designated =>")), None))
    if not requirements[0] or requirements[0] != requirements[1]:
        raise SystemExit("This identity did not produce a stable designated requirement.")


def setup(selected):
    current = pinned() if selected is None else None
    available = identities()
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        if selected is not None:
            key = fingerprint(selected)
            if key not in available:
                raise SystemExit("No matching code signing identity in Keychain.")
        elif current:
            key = current
        else:
            matches = [k for k, name in available.items() if name == NAME]
            if len(matches) > 1:
                raise SystemExit("Several ChordRunner identities found. Specify the certificate fingerprint.")
            if matches:
                key = matches[0]
            else:
                key, data = generate(folder)
                script = Path(__file__).with_name("import_identity.swift")
                subprocess.run(["/usr/bin/xcrun", "swift", script, "--install"], input=data, check=True)
                if key not in identities():
                    raise SystemExit("Keychain did not make the new identity available for code signing.")
        verify_signer(folder, key)
        PIN.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=PIN.parent, mode="w", delete=False) as f:
            f.write(key + "\n")
        os.replace(f.name, PIN)
    print("Verified and saved the local signing identity. Run ./build.sh --local-test.")


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["resolve"]:
            print(resolve())
        elif sys.argv[1:2] == ["setup"] and len(sys.argv) in (2, 3):
            if os.getuid() < 501 or os.geteuid() != os.getuid():
                sys.exit("Run as your normal login user.")
            setup(sys.argv[2] if len(sys.argv) == 3 else None)
        else:
            sys.exit("Expected resolve or setup [FINGERPRINT].")
    except (OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Local signing failed: {error}")
