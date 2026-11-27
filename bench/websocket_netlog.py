"""Pair Chromium's WebSocket frame sizes with the demo edit probe's decoded replies."""

import argparse
import json
from pathlib import Path
from statistics import median
from urllib.parse import urlsplit


def liveview_frames(netlog):
    event_types = netlog["constants"]["logEventTypes"]
    streams = {}
    for event in netlog["events"]:
        source = event["source"]["id"]
        params = event.get("params", {})
        if event["type"] == event_types["HTTP_TRANSACTION_SEND_REQUEST_HEADERS"]:
            parts = params.get("line", "").split()
            if len(parts) >= 2 and urlsplit(parts[1]).path == "/live/websocket":
                streams[source] = {"deflate": False, "frames": []}
        elif source in streams:
            stream = streams[source]
            if event["type"] == event_types["HTTP_TRANSACTION_READ_RESPONSE_HEADERS"]:
                stream["deflate"] = any(
                    header.lower().startswith("sec-websocket-extensions:")
                    and "permessage-deflate" in header.lower()
                    for header in params.get("headers", [])
                )
            elif event["type"] == event_types["WEBSOCKET_RECV_FRAME_HEADER"]:
                if params["opcode"] == 0 or (params["opcode"] == 1 and not params["final"]):
                    raise ValueError("The demo probe expects complete text messages")
                if params["opcode"] == 1:
                    stream["frames"].append(params)
    return list(streams.values())


def report(netlog, probe):
    streams = liveview_frames(netlog)
    if not probe or len(streams) != len(probe):
        raise ValueError("Expected one LiveView connection per reported list size")
    for stream, sample in zip(streams, probe):
        frames = stream["frames"]
        sizes = []
        decoded_sizes = []
        ordinals = [number for number, _ in sample["responseFrames"]]
        if len(ordinals) != sample["samples"] or ordinals != sorted(set(ordinals)):
            raise ValueError("Expected one ordered frame number per measured reply")
        for number, decoded in sample["responseFrames"]:
            if number < 1 or number > len(frames):
                raise ValueError("Reply number is outside the recorded text frames")
            frame = frames[number - 1]
            size = frame["payload_length"]
            if frame["reserved1"] != stream["deflate"]:
                raise ValueError("Frame compression differs from the handshake")
            if not stream["deflate"] and size != decoded:
                raise ValueError("Uncompressed frame length differs from decoded reply length")
            sizes.append(size)
            decoded_sizes.append(decoded)
        print(json.dumps({
            "rows": sample["rows"],
            "serverOnly": sample["serverOnly"],
            "deflate": stream["deflate"],
            "samples": sample["samples"],
            "decodedMedianBytes": median(decoded_sizes),
            "framePayloadBytes": {"min": min(sizes), "median": median(sizes), "max": max(sizes)},
        }))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("netlog", type=Path)
    parser.add_argument("probe_output", type=Path)
    args = parser.parse_args()
    report(json.loads(args.netlog.read_text()), [
        json.loads(line)
        for line in args.probe_output.read_text().splitlines()
        if line.startswith('{"rows":')
    ])
