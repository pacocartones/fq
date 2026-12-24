#!/usr/bin/env bash
# prints case<TAB>result, files are made by the real writers
root=$PWD; w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
CGO_ENABLED=0 go build -o "$w/fq" . || exit 1
cd "$w"; printf 'hello hello hello\n' > a.txt; cp a.txt b.txt
command -v zip >/dev/null || { sudo apt-get update -q; sudo apt-get install -yq zip; } >/dev/null 2>&1
Q='[.local_files[]? | [(.compression_method|tostring), (try (.compressed|tobytes.size) catch null), (try (.uncompressed|tobytes|tostring|.[0:18]) catch null), .data_indicator.compressed_size, .data_indicator.uncompressed_size]] + [[keys[]|select(startswith("gap"))]] + [[._error.error? // empty]]'
show() { # name file [fq options]
  local n=$1 f=$2; shift 2
  printf '%s\t%s B, unzip says %s; %s\n' "$n" "$(stat -c %s "$f")" "$(unzip -tq "$f" 2>&1 | tail -1 | cut -c1-60 | tr '\t' ' ')" "$(timeout 60 ./fq -d zip "$@" -c "$Q" "$f" 2>&1 | tr '\n\t' '  ' | cut -c1-400)"
}
# everyday
zip -q f.zip a.txt b.txt; show 'zip f.zip files' f.zip
zip -q - a.txt b.txt | cat > p.zip; show 'zip - files, pipe' p.zip
cat a.txt | zip -q | cat > s.zip; show 'stdin, pipe' s.zip
cat a.txt | zip -q > r.zip; show 'stdin, redirect' r.zip
show 'stdin, pipe, uncompress=false' s.zip -o uncompress=false
# others
cat a.txt | zip -q -0 | cat > s0.zip; show 'stdin -0, pipe' s0.zip
cat a.txt | zip -q -Z bzip2 | cat > sb.zip; show 'stdin bzip2, pipe' sb.zip
cat a.txt | zip -q -P x | cat > se.zip; show 'stdin encrypted, pipe' se.zip
: | zip -q | cat > e.zip; show 'empty stdin, pipe' e.zip
zip -q --force-zip64 - a.txt b.txt | cat > pz.zip; show 'zip -fz - files, pipe' pz.zip
cat > z.py <<'P'
import sys, zipfile
m, comp = sys.argv[1], int(sys.argv[2])
with zipfile.ZipFile(sys.stdout.buffer, "w", comp) as z:
    for n in ("a.txt", "b.txt"):
        if m == "str": z.writestr(n, b"hello hello hello\n")
        else:
            with z.open(n, "w", force_zip64=m == "force") as f: f.write(b"hello hello hello\n")
P
for m in str open force; do for c in 0 8; do python3 z.py $m $c | cat > py.zip; show "python $m method $c, pipe" py.zip; done; done
cat > Z.java <<'P'
import java.util.zip.*;
class Z { public static void main(String[] a) throws Exception { var z = new ZipOutputStream(System.out);
 for (var n : new String[]{"a.txt","b.txt"}) { z.putNextEntry(new ZipEntry(n)); z.write("hello hello hello\n".getBytes()); z.closeEntry(); } z.close(); } }
P
java Z.java > j.zip; show 'java ZipOutputStream' j.zip
mkdir g; cat > g/main.go <<'P'
package main

import ("archive/zip"; "io"; "os"; "strconv")

type zero struct{}
func (zero) Read(p []byte) (int, error) { clear(p); return len(p), nil }
func main() {
	z := zip.NewWriter(os.Stdout)
	n, _ := strconv.ParseInt(os.Args[1], 10, 64)
	for _, s := range []string{"a.txt", "b.txt"} { w, _ := z.Create(s); io.CopyN(w, zero{}, n); n = 18 }
	z.Close()
}
P
(cd g && go mod init g >/dev/null 2>&1 && go build -o ../gz .)
./gz 18 > g.zip; show 'go archive/zip' g.zip
./gz 4500000000 > gb.zip; show 'go archive/zip 4.5 GB, uncompress=false' gb.zip -o uncompress=false
# the repository's own files
for f in "$root"/format/zip/testdata/*.zip; do case $f in *bigzero*) ;; *) show "$(basename "$f")" "$f";; esac; done
# broken: the size in the central directory is wrong (too big, too small), in a deflated and in a stored entry
cat > dmg.py <<'P'
import sys
b = bytearray(open(sys.argv[1], "rb").read()); i = b.index(b"PK\x01\x02") + 20
b[i:i+4] = int(sys.argv[2]).to_bytes(4, "little"); open(sys.argv[3], "wb").write(b)
P
python3 z.py str 8 | cat > d8.zip; python3 z.py str 0 | cat > d0.zip
for n in 5 100000; do for m in 8 0; do python3 dmg.py d$m.zip $n dm.zip; show "damaged central size $n, method $m" dm.zip; done; done
head -c 60 s.zip > t.zip; show 'truncated' t.zip
# review-115: a small entry of Go 1.26 at an offset above 4 GiB, and sizes that reach the end of the file
mkdir o; cat > o/main.go <<'P'
package main

import ("archive/zip"; "io"; "os"; "strconv")

func main() {
	f, _ := os.Create(os.Args[1])
	n, _ := strconv.ParseInt(os.Args[2], 10, 64)
	m, _ := strconv.Atoi(os.Args[3])
	f.Seek(n, 0)
	z := zip.NewWriter(f)
	z.SetOffset(n)
	for _, s := range []string{"a.txt", "b.txt"} { w, _ := z.CreateHeader(&zip.FileHeader{Name: s, Method: uint16(m)}); io.WriteString(w, "hello hello hello\n") }
	z.Close()
}
P
(cd o && printf 'module o\n\ngo 1.26\n' > go.mod && GOTOOLCHAIN=go1.26.0 go build -o ../go126 . && go build -o ../go127 .)
go version go126 go127 | sed "s/^go\(12.\): /version go\1\t/"
for g in go126 go127; do for m in 8 0; do ./$g big.zip 4400000000 $m; show "$g, small entries at 4.4 GB, method $m" big.zip; rm big.zip; done; done
for n in 60 100 150 200 210 220 227; do python3 dmg.py d0.zip $n dm.zip; show "damaged central size $n of $(stat -c %s d0.zip), method 0" dm.zip; done
