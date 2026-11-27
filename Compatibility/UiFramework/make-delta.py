"""Make a deterministic copy/literal patch with no dependencies beyond Python's standard library."""
import base64
import hashlib
import json
import sys
from collections import defaultdict
from pathlib import Path

def make_delta(source, target):
    k = 24
    offsets = defaultdict(list)
    for i in range(0, len(source) - k + 1, 4):
        bucket = offsets[source[i:i+k]]
        if len(bucket) < 8:
            bucket.append(i)
    chunks, at, literal_start, previous_end = [], 0, 0, 0
    while at < len(target):
        sample = target[at:at+k]
        candidates = offsets.get(sample, ())
        if len(sample) == k and source[previous_end:previous_end+k] == sample:
            candidates = (previous_end, *candidates)
        best_start, best_len = 0, 0
        for offset in candidates:
            end = min(len(target) - at, len(source) - offset)
            n = k
            while n + 256 <= end and source[offset+n:offset+n+256] == target[at+n:at+n+256]:
                n += 256
            while n < end and source[offset+n] == target[at+n]:
                n += 1
            if n > best_len:
                best_start, best_len = offset, n
        if best_len < k:
            at += 1
            continue
        if literal_start != at:
            chunks.append({"literal": base64.b64encode(target[literal_start:at]).decode("ascii")})
        chunks.append({"sourceOffset": best_start, "length": best_len})
        at += best_len
        previous_end = best_start + best_len
        literal_start = at
    if literal_start < len(target):
        chunks.append({"literal": base64.b64encode(target[literal_start:]).decode("ascii")})
    return dict(inputSha256=hashlib.sha256(source).hexdigest().upper(),
                outputSha256=hashlib.sha256(target).hexdigest().upper(), outputLength=len(target), chunks=chunks)

def main():
    stock, candidate, destination = map(Path, sys.argv[1:])
    original, final = stock.read_bytes(), candidate.read_bytes()
    document = make_delta(original, final)
    rebuilt = b"".join(base64.b64decode(r["literal"], validate=True) if "literal" in r
                       else original[r["sourceOffset"]:r["sourceOffset"]+r["length"]] for r in document["chunks"])
    if rebuilt != final:
        raise SystemExit("Copy/literal verification failed")
    destination.write_text(json.dumps(document, indent=2) + "\n", encoding="ascii", newline="\n")
    literal = sum(len(base64.b64decode(r["literal"])) for r in document["chunks"] if "literal" in r)
    print(f"{len(document['chunks'])} chunks, {literal} literal bytes, {len(final)-literal} bytes copied from the original")
if __name__ == "__main__":
    main()
