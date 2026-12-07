#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
root=$PWD
engine=${TEX_ENGINE:-lualatex}
case ${1:-all} in
  all) ./compile.sh pdf; exec ./compile.sh site ;;
  pdf|pdf-od|site) target=$1 ;;
  *) echo "Usage: $0 [pdf|pdf-od|site|all]" >&2; exit 2 ;;
esac

tools=("$engine" bibtex makeindex)
if [[ $target == site ]]; then tools+=(lwarpmk pdftotext pdftocairo pdfseparate pdfcrop gs); fi
for tool in "${tools[@]}"; do
  command -v "$tool" >/dev/null || { echo "Missing build dependency: $tool" >&2; exit 1; }
done

# Lwarp writes auxiliary files in the current directory. Never consume a
# previous build's .aux, .bbl, HTML, or lwarpmk.conf as a source file.
work="$root/build/work-$target"
rm -rf "$work"
mkdir -p "$work"
cp hm.bib *.sty insbox.tex "$work/"
cp -R images "$work/"
{
  case $target in
    pdf-od) echo '\def\HMOpenDyslexic{}' ;;
    site) echo '\def\HMWeb{}' ;;
  esac
  cat hm.tex
} > "$work/hm.tex"
cd "$work"

tex() { "$engine" -interaction=nonstopmode -file-line-error "$@" </dev/null; }
bootstrap() { tex "$1.tex" || echo "Retrying $1 after auxiliary files are available" >&2; }
finish() {
  local job=$1
  bibtex "$job"
  makeindex -s lwarp.ist "$job.idx"
  bootstrap "$job"
  # The bibliography and TOC can move labels and index entries. Rerun on
  # TeX's request, but don't spin forever for an unstable reference.
  local pass
  for pass in 1 2 3; do
    makeindex -s lwarp.ist "$job.idx"
    tex -halt-on-error "$job.tex"
    grep -q 'Rerun to get cross-references right' "$job.log" || return 0
  done
  echo "Cross-references did not stabilize: see $PWD/$job.log" >&2
  return 1
}
bootstrap hm
if [[ $target != site ]]; then
  finish hm
  mkdir -p "$root/build/assets"
  name=tg; [[ $target != pdf-od ]] || name=od
  cp hm.pdf "$root/build/assets/hm-$name.pdf"
  exit 0
fi

# Drive the HTML TeX passes directly: lwarpmk html otherwise starts TeX in
# interactive error-stop mode before BibTeX has seen hm_html.aux.
bootstrap hm_html
finish hm_html
lwarpmk pdftohtml
for pdf in images/*.pdf; do pdftocairo -svg "$pdf" "${pdf%.pdf}.svg"; done
# Older lwarpmk launches background converters. Drain their diagnostic pipe
# before checking the results and copying them to the published tree.
lwarpmk limages 2>&1 | cat
while IFS='|' read -r _ page _ image _; do
  case $page in ''|end) continue ;; esac
  [[ $page != 0 && -s hm-images/$image.svg ]] || { echo "Missing Lwarp image: $image (page $page)" >&2; exit 1; }
done < hm-images.txt
mkdir -p public/images public/hm-images
cp index.html chapter-*.html *.css public/
cp images/*.svg images/*.jpg public/images/
cp hm-images/*.svg public/hm-images/
rm -rf "$root/build/public"
mv public "$root/build/public"
