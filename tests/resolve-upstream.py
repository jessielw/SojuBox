"""Resolve a stable upstream image and emit its immutable build inputs."""

import json
import os
import re
import subprocess
import time
import urllib.error
import urllib.request


IMAGE = "codeberg.org/emersion/soju"
API = "https://codeberg.org/api/v1/repos/emersion/soju/releases/latest"
# Codeberg rejects the default urllib User-Agent with HTTP 403.
USER_AGENT = "container-image-ci/1.0"
ATTEMPTS = 4


def inspect(reference, *options):
    return subprocess.check_output(
        ["docker", "buildx", "imagetools", "inspect", reference, *options],
        text=True,
    )


def fetch_json(url):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    for attempt in range(1, ATTEMPTS + 1):
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            # Other 4xx responses will not succeed on retry.
            if error.code != 429 and error.code < 500:
                raise SystemExit(f"{url} returned HTTP {error.code}: {error.read(200)!r}")
            failure = error
        except OSError as error:
            failure = error
        if attempt < ATTEMPTS:
            time.sleep(5 * 2 ** (attempt - 1))
    raise SystemExit(f"{url} failed after {ATTEMPTS} attempts: {failure}")


tag = fetch_json(API)["tag_name"]
if not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
    raise SystemExit(f"Expected a stable upstream release, received {tag!r}")
version = tag[1:]

for image_tag in (tag, version, "latest"):
    reference = f"{IMAGE}:{image_tag}"
    try:
        descriptor = json.loads(inspect(reference, "--format", "{{json .Manifest}}"))
        digest = descriptor["digest"]
        manifest = json.loads(inspect(f"{IMAGE}@{digest}", "--raw"))
    except subprocess.CalledProcessError:
        continue
    platforms = [
        entry["platform"]["architecture"]
        for entry in manifest.get("manifests", [])
        if entry.get("platform", {}).get("os") == "linux"
    ]
    if not platforms:
        details = json.loads(inspect(f"{IMAGE}@{digest}", "--format", "{{json .Image}}"))
        if details.get("os") == "linux":
            platforms = [details["architecture"]]
    if image_tag == "latest":
        # A moving tag is usable only when every selected image identifies the same release.
        for architecture in set(platforms) & {"amd64", "arm64"}:
            subprocess.run(
                ["docker", "pull", "--platform", f"linux/{architecture}", f"{IMAGE}@{digest}"],
                check=True,
            )
            labels = subprocess.check_output(
                ["docker", "image", "inspect", "--format", "{{json .Config.Labels}}", f"{IMAGE}@{digest}"],
                text=True,
            )
            label_version = (json.loads(labels) or {}).get("org.opencontainers.image.version", "")
            if label_version not in (tag, version):
                raise SystemExit("The upstream latest image does not identify the stable release.")
    break
else:
    raise SystemExit(f"No upstream image found for {tag}")

platforms = [arch for arch in ("amd64", "arm64") if arch in platforms]
if "amd64" not in platforms:
    raise SystemExit("Upstream must publish linux/amd64 for the Unraid release.")
if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
    raise SystemExit("Invalid upstream digest.")
with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
    output.write(f"version={version}\ndigest={digest}\nplatforms={json.dumps(platforms)}\n")
