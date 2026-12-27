#!/usr/bin/env python3
"""Create (or reuse) an App Store provisioning profile for one bundle id, tied to
the local Apple Distribution certificate, using an App Store Connect API key.
usage: asc_profile.py <key id> <issuer id> <bundle id> <profile name>
Prints the profile name and UUID. Never prints key material."""
import base64, json, os, subprocess, sys, time, urllib.request, urllib.error, urllib.parse, plistlib

key_id, issuer, bundle, name = sys.argv[1:5]
key_path = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{key_id}.p8")

def b64(b): return base64.urlsafe_b64encode(b).rstrip(b"=")

def token():
    head = b64(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    body = b64(json.dumps({"iss": issuer, "iat": int(time.time()), "exp": int(time.time()) + 600,
                           "aud": "appstoreconnect-v1"}).encode())
    msg = head + b"." + body
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key_path], input=msg,
                         capture_output=True, check=True).stdout
    # DER ECDSA signature -> raw r||s
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7f)
    def read(i):
        assert der[i] == 2
        n = der[i + 1]
        return int.from_bytes(der[i + 2:i + 2 + n], "big"), i + 2 + n
    r, i = read(i); s, i = read(i)
    return (msg + b"." + b64(r.to_bytes(32, "big") + s.to_bytes(32, "big"))).decode()

TOK = token()

def call(method, path, body=None):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + TOK, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=40) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        detail = e.read().decode()[:400]
        sys.exit(f"{method} {path.split('?')[0]} -> {e.code}: {detail}")

q = urllib.parse.quote
bid = [b for b in call("GET", f"/v1/bundleIds?filter[identifier]={q(bundle)}&limit=20")["data"]
       if b["attributes"]["identifier"] == bundle]
if not bid: sys.exit("bundle id not found on the account")
bid = bid[0]["id"]

pem = subprocess.run(["security", "find-certificate", "-c", "Apple Distribution", "-p"],
                     capture_output=True, text=True).stdout
serial = subprocess.run(["openssl", "x509", "-noout", "-serial"], input=pem, capture_output=True,
                        text=True).stdout.strip().split("=")[-1].upper().lstrip("0")
certs = call("GET", "/v1/certificates?limit=200")["data"]
mine = [c for c in certs if c["attributes"].get("serialNumber", "").upper().lstrip("0") == serial]
if not mine: sys.exit("the local distribution certificate is not on the account (serial ends %s)" % serial[-6:])
cert = mine[0]
print("certificate:", cert["attributes"]["certificateType"], "expires", cert["attributes"]["expirationDate"][:10])

# --capability <TYPE> (repeatable) switches a capability on for the bundle id first.
ENTITLEMENT = {"PUSH_NOTIFICATIONS": "aps-environment", "ASSOCIATED_DOMAINS": "com.apple.developer.associated-domains"}
wanted = [sys.argv[i + 1] for i, a in enumerate(sys.argv[:-1]) if a == "--capability"]
have = {c["attributes"]["capabilityType"] for c in call("GET", f"/v1/bundleIds/{bid}/bundleIdCapabilities")["data"]}
for cap in wanted:
    if cap not in have:
        call("POST", "/v1/bundleIdCapabilities", {"data": {"type": "bundleIdCapabilities",
             "attributes": {"capabilityType": cap, "settings": []},
             "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}}}}})
        print("enabled capability:", cap)


def entitlements(profile):
    xml = subprocess.run(["security", "cms", "-D"], input=base64.b64decode(profile["attributes"]["profileContent"]),
                         capture_output=True).stdout
    return plistlib.loads(xml).get("Entitlements", {})


existing = [p for p in call("GET", f"/v1/profiles?filter[name]={q(name)}&limit=20")["data"]
            if p["attributes"]["name"] == name]
# An existing profile is reused unless it lacks a wanted capability (or --fresh).
stale = bool(existing) and any(ENTITLEMENT.get(c) and ENTITLEMENT[c] not in entitlements(existing[0]) for c in wanted)
if existing and existing[0]["attributes"]["profileState"] == "ACTIVE" and "--fresh" not in sys.argv and not stale:
    prof = existing[0]
    print("reusing profile")
else:
    for p in existing:
        req = urllib.request.Request("https://api.appstoreconnect.apple.com/v1/profiles/" + p["id"], method="DELETE",
                                     headers={"Authorization": "Bearer " + TOK})
        urllib.request.urlopen(req, timeout=40).read()
    prof = call("POST", "/v1/profiles", {"data": {"type": "profiles",
        "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid}},
                          "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]}}}})["data"]
    print("created profile")
content = base64.b64decode(prof["attributes"]["profileContent"])
uuid = prof["attributes"]["uuid"]
d = os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles")
os.makedirs(d, exist_ok=True)
open(os.path.join(d, uuid + ".mobileprovision"), "wb").write(content)
ent = entitlements(prof)
print("profile:", name, uuid, "expires", prof["attributes"]["expirationDate"][:10])
print("associated domains in profile:", "com.apple.developer.associated-domains" in ent)
print("push in profile:", "aps-environment" in ent)
