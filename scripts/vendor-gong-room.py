#!/usr/bin/env python3
"""Build the offline Agent Flow extension from the public Gong Room catalogue.
Use --source /path/to/gong-room to refresh its data, or --check to verify it.
Use --pitch /path/to/gong-room to refresh pitch metadata only (requires NumPy).
Use --length /path/to/gong-room to refresh only how long sounds last, without new sounds.
No star lists, agent code or user preferences are shipped. — GPT-6.3 Astra
"""
import argparse
import hashlib
import json
from statistics import median
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

DEST = Path(__file__).resolve().parents[1] / "VoiceInk/Resources"
MANIFEST = DEST / "GongRoom.json"
PITCH = DEST / "GongRoomPitch.json"
LENGTH = DEST / "GongRoomLength.json"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def vendor_length(source):
    """Gong Room owns these numbers. Copy them so recordings match Codex sends without it installed."""
    policy = (source / "assets/length.json").read_bytes()
    json.loads(policy)
    LENGTH.write_bytes(policy)


def vendor(source):
    assets = source / "assets"
    catalogue = (assets / "rotation.json").read_bytes()
    tracks = json.loads(catalogue)["tracks"]
    result = {"source": "https://github.com/EthanSK/gong-room",
              "catalogueSHA256": digest(catalogue), "packs": []}
    for name in sorted({t["pack"] for t in tracks}):
        if not name.replace("-", "").isalnum():
            raise ValueError("Invalid pack name")
        audio = DEST / ("GongRoom-" + name + ".zip")
        with ZipFile(assets / "packs" / (name + ".zip")) as original, ZipFile(audio, "w") as output:
            for track in tracks:
                if track["pack"] == name:
                    for strike in track["strikes"]:
                        wav = strike["file"] + ".wav"
                        if Path(wav).name != wav:
                            raise ValueError("Invalid filename")
                        output.writestr(ZipInfo(wav), original.read(wav), compress_type=ZIP_DEFLATED)
        result["packs"].append({"file": audio.name,"sha256": digest(audio.read_bytes())})
    (DEST / "GongRoomCatalogue.json").write_bytes(catalogue)
    vendor_length(source)
    vendor_pitch(source)
    MANIFEST.write_text(json.dumps(result, indent=2) + "\n")


def vendor_pitch(source):
    from gong_pitch import generate
    assets = source / "assets"
    generate(assets, json.loads((assets / "rotation.json").read_bytes())["tracks"], PITCH)


def check():
    manifest = json.loads(MANIFEST.read_bytes())
    data = (DEST / "GongRoomCatalogue.json").read_bytes()
    if digest(data) != manifest["catalogueSHA256"]:
        raise ValueError("Unexpected catalogue")
    expected = {s["file"] + ".wav" for t in json.loads(data)["tracks"] for s in t["strikes"]}
    pitch = json.loads(PITCH.read_bytes())
    if pitch["version"] != 1 or not expected.issubset({s+".wav" for s in pitch["strikes"]}):
        raise ValueError("Missing gong pitch metadata")
    if pitch["targetHz"] != round(median(row["sourceHz"] for row in pitch["strikes"].values()), 2):
        raise ValueError("Gong pitch must match the median of all measured strikes")
    for pack in manifest["packs"]:
        audio = DEST / pack["file"]
        if digest(audio.read_bytes()) != pack["sha256"]:
            raise ValueError("Unexpected sound pack")
        with ZipFile(audio) as archive:
            for member in archive.namelist():
                if member not in expected or not archive.read(member).startswith(b"RIFF"):
                    raise ValueError("Unexpected sound")
                expected.remove(member)
    if expected:
        raise ValueError("Missing sounds")
    json.loads(LENGTH.read_bytes())
    print("Gong Room sound packs verified.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--check", action="store_true")
    action.add_argument("--source", type=Path)
    action.add_argument("--pitch", type=Path)
    action.add_argument("--length", type=Path)
    args = parser.parse_args()
    if args.source:
        vendor(args.source)
    if args.pitch:
        vendor_pitch(args.pitch)
    if args.length:
        vendor_length(args.length)
    check()
