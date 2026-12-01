#!/usr/bin/env bash

set -Eeuo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CLASS_DIR=$REPO_DIR/texmf/tex/latex/boost
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/boostreport-toc-test.XXXXXX")
trap 'rm -rf -- "$WORK_DIR"' EXIT

for command in lualatex pdftotext awk; do
    if ! command -v "$command" >/dev/null 2>&1; then
        printf 'Required command not found: %s\n' "$command" >&2
        exit 1
    fi
done

cat > "$WORK_DIR/toc-regression.tex" <<'EOF'
\documentclass{boostreport}
\usepackage{pdflscape}
\title{TOC regression}
\setcounter{secnumdepth}{3}
\AtBeginDocument{\setcounter{tocdepth}{3}}
\newsavebox{\filledmarker}
\newsavebox{\openmarker}

\begin{document}
\tableofcontents
\chapter{Portrait chapter}
\section*{Portrait heading before landscape}
\section{Portrait heading}
\subsection{Subsection}
\subsubsection{Numbered level four}
\subsubsection*{Unnumbered level four}
\addcontentsline{toc}{subsubsection}{Unnumbered level four}
Content.
\noindent\verb|LongPathStart/webcentral-ar-rsr-api/src/test/java/com/aremis/api/rsr/model/plugin/ServiceProviderGetNewRequestsTestWithAnExceptionallyLongUnbrokenFileNameToForceCharacterLevelLineWrapping.java/LongPathEnd|
\clearpage
\begin{landscape}
\chapter*{ChapterProbe}
\section*{SectionProbe}
\subsection*{SubsectionProbe}
\subsubsection*{SubsubsectionProbe}
\begin{itemize}
\item First-level item
  \begin{itemize}
  \item Second-level item
    \sbox{\filledmarker}{\labelitemii}
    \begin{itemize}
    \item Third-level item
      \sbox{\openmarker}{\labelitemiii}
      \ifdim\ht\filledmarker>\ht\openmarker\else
        \errmessage{Expected the filled list marker to be taller than the open marker}
      \fi
      \ifdim\wd\filledmarker>1.1\wd\openmarker\else
        \errmessage{Expected the filled list marker diameter to exceed the open marker by at least 10 percent}
      \fi
    \end{itemize}
  \end{itemize}
\end{itemize}
\section{Section heading in landscape}
\subsection{Subsection heading in landscape}
\subsubsection{Subsubsection heading in landscape}
\end{landscape}
\clearpage
\section*{Portrait heading after landscape}
\end{document}
EOF

export TEXINPUTS="$CLASS_DIR//:${TEXINPUTS:-}"

for pass in 1 2; do
    if ! lualatex \
        -output-directory="$WORK_DIR" \
        -interaction=nonstopmode \
        -halt-on-error \
        "$WORK_DIR/toc-regression.tex" \
        > "$WORK_DIR/lualatex-$pass.log" 2>&1; then
        tail -n 50 "$WORK_DIR/lualatex-$pass.log" >&2
        exit 1
    fi
done

pdftotext -layout "$WORK_DIR/toc-regression.pdf" "$WORK_DIR/toc-regression-layout.txt"
long_path=LongPathStart/webcentral-ar-rsr-api/src/test/java/com/aremis/api/rsr/model/plugin/ServiceProviderGetNewRequestsTestWithAnExceptionallyLongUnbrokenFileNameToForceCharacterLevelLineWrapping.java/LongPathEnd
start_line=$(grep -nF 'LongPathStart' "$WORK_DIR/toc-regression-layout.txt" | cut -d: -f1)
end_line=$(grep -nF 'LongPathEnd' "$WORK_DIR/toc-regression-layout.txt" | cut -d: -f1)
if [[ -z $start_line || -z $end_line || $start_line == "$end_line" ]] ||
   ! tr -d '[:space:]' < "$WORK_DIR/toc-regression-layout.txt" |
       grep -Fq "$long_path"; then
    printf 'Expected a long inline path to wrap while preserving its full text.\n' >&2
    exit 1
fi

cat > "$WORK_DIR/orphan-heading.tex" <<'EOF'
\documentclass{boostreport}
\title{Orphan heading regression}
\begin{document}
Some preceding content.
\vspace*{0.95\textheight}
\section{Heading stays with content}
A typographic closing quote: ” and apostrophe: ’.
\begin{tabular}{l}
Following table content.
\end{tabular}
\end{document}
EOF

if ! lualatex \
    -output-directory="$WORK_DIR" \
    -interaction=nonstopmode \
    -halt-on-error \
    "$WORK_DIR/orphan-heading.tex" \
    > "$WORK_DIR/orphan-heading.log" 2>&1; then
    tail -n 50 "$WORK_DIR/orphan-heading.log" >&2
    exit 1
fi

if grep -Eq 'Missing character: There is no [”’] \(U\+201[9D]\)' "$WORK_DIR/orphan-heading.log"; then
    printf 'Expected the class to render Unicode typographic quotes without missing-character warnings.\n' >&2
    exit 1
fi

pdftotext -f 1 -l 1 "$WORK_DIR/orphan-heading.pdf" "$WORK_DIR/orphan-page-one.txt"
pdftotext -f 2 -l 2 "$WORK_DIR/orphan-heading.pdf" "$WORK_DIR/orphan-page-two.txt"
if grep -Fq 'Heading stays with content' "$WORK_DIR/orphan-page-one.txt" ||
   ! grep -Fq 'Heading stays with content' "$WORK_DIR/orphan-page-two.txt" ||
   ! grep -Fq 'Following table content' "$WORK_DIR/orphan-page-two.txt"; then
    printf 'Expected the section heading and following table to start together on page two.\n' >&2
    exit 1
fi

toc_file=$WORK_DIR/toc-regression.toc
if ! grep -Fq \
    '\contentsline {subsubsection}{\numberline {1.1.1.1}Numbered level four}' \
    "$toc_file"; then
    printf 'Expected the numbered level-four heading in the table of contents.\n' >&2
    exit 1
fi

if ! grep -Fq \
    '\contentsline {subsubsection}{Unnumbered level four}' \
    "$toc_file"; then
    printf 'Expected the unnumbered level-four heading in the table of contents.\n' >&2
    exit 1
fi

pdftotext -bbox -f 1 -l 1 \
    "$WORK_DIR/toc-regression.pdf" \
    "$WORK_DIR/toc-regression.html"

word_xmin() {
   local file=$1
   local pattern=$2

   awk -v pattern="$pattern" '
   index($0, pattern) {
       if (match($0, /xMin="[0-9.]+"/)) {
           print substr($0, RSTART + 6, RLENGTH - 7)
           exit
       }
   }
' "$file"
}

subsection_number_x=$(word_xmin "$WORK_DIR/toc-regression.html" '>1.1.1.</word>')
numbered_level_four_x=$(word_xmin "$WORK_DIR/toc-regression.html" '>1.1.1.1.Numbered</word>')
unnumbered_level_four_x=$(word_xmin "$WORK_DIR/toc-regression.html" '>Unnumbered</word>')

if [[ -z $subsection_number_x || -z $numbered_level_four_x ]] ||
   ! awk -v parent="$subsection_number_x" -v child="$numbered_level_four_x" \
       'BEGIN { exit !(child > parent + 20) }'; then
   printf 'Expected numbered level-four entry to be indented relative to its parent (parent x=%s, entry x=%s).\n' \
       "${subsection_number_x:-missing}" \
       "${numbered_level_four_x:-missing}" >&2
   exit 1
fi

if [[ -z $numbered_level_four_x || -z $unnumbered_level_four_x ]] ||
   ! awk -v numbered="$numbered_level_four_x" \
       -v unnumbered="$unnumbered_level_four_x" \
       'BEGIN { distance = unnumbered - numbered; exit !(distance > 30 && distance < 45) }'; then
   printf 'Expected unnumbered entry to align with the title position of the numbered level-four entry (number x=%s, unnumbered x=%s).\n' \
       "${numbered_level_four_x:-missing}" \
       "${unnumbered_level_four_x:-missing}" >&2
   exit 1
fi

pdftotext -bbox \
    "$WORK_DIR/toc-regression.pdf" \
    "$WORK_DIR/all-pages.html"

portrait_heading_x=$(word_xmin "$WORK_DIR/all-pages.html" '>before</word>')
portrait_after_x=$(word_xmin "$WORK_DIR/all-pages.html" '>after</word>')
landscape_chapter_x=$(word_xmin "$WORK_DIR/all-pages.html" '>ChapterProbe</word>')
landscape_section_x=$(word_xmin "$WORK_DIR/all-pages.html" '>SectionProbe</word>')
landscape_subsection_x=$(word_xmin "$WORK_DIR/all-pages.html" '>SubsectionProbe</word>')
landscape_subsubsection_x=$(word_xmin "$WORK_DIR/all-pages.html" '>SubsubsectionProbe</word>')
item_one_x=$(word_xmin "$WORK_DIR/all-pages.html" '>First-level</word>')
item_two_x=$(word_xmin "$WORK_DIR/all-pages.html" '>Second-level</word>')
item_three_x=$(word_xmin "$WORK_DIR/all-pages.html" '>Third-level</word>')

if [[ -z $landscape_chapter_x || -z $landscape_section_x ||
    -z $landscape_subsection_x || -z $landscape_subsubsection_x ]] ||
    ! awk -v chapter="$landscape_chapter_x" \
        -v section="$landscape_section_x" \
        -v subsection="$landscape_subsection_x" \
        -v subsubsection="$landscape_subsubsection_x" \
        'BEGIN { exit !(chapter > 30 && section > 30 && subsection > 30 && subsubsection > 30) }'; then
    printf 'Expected all heading levels to remain inside the landscape page margins (chapter x=%s, section x=%s, subsection x=%s, subsubsection x=%s).\n' \
        "${landscape_chapter_x:-missing}" \
        "${landscape_section_x:-missing}" \
        "${landscape_subsection_x:-missing}" \
        "${landscape_subsubsection_x:-missing}" >&2
    exit 1
fi

if ! awk -v chapter="$landscape_chapter_x" \
    -v section="$landscape_section_x" \
    -v subsection="$landscape_subsection_x" \
    -v subsubsection="$landscape_subsubsection_x" '
    BEGIN {
        first = section - chapter
        second = subsection - section
        third = subsubsection - subsection
        exit !(first > 0 && first < 10 &&
            second > 0 && second < 10 &&
            third > 0 && third < 10)
    }
'; then
    printf 'Expected chapter, section, subsection, and subsubsection offsets to step inward by about 0.1 cm per level (chapter x=%s, section x=%s, subsection x=%s, subsubsection x=%s).\n' \
        "${landscape_chapter_x:-missing}" \
        "${landscape_section_x:-missing}" \
        "${landscape_subsection_x:-missing}" \
        "${landscape_subsubsection_x:-missing}" >&2
    exit 1
fi

if [[ -z $item_one_x || -z $item_two_x || -z $item_three_x ]] ||
    ! awk -v one="$item_one_x" -v two="$item_two_x" -v three="$item_three_x" '
    BEGIN {
        first = two - one
        second = three - two
        exit !(first > 10 && first < 35 && second > 10 && second < 35)
    }
'; then
    printf 'Expected nested itemize text to use consistent, compact indentation (level 1 x=%s, level 2 x=%s, level 3 x=%s).\n' \
        "${item_one_x:-missing}" \
        "${item_two_x:-missing}" \
        "${item_three_x:-missing}" >&2
    exit 1
fi

if [[ -z $portrait_heading_x || -z $portrait_after_x ]] ||
    ! awk -v before="$portrait_heading_x" -v after="$portrait_after_x" \
        'BEGIN { difference = before - after; if (difference < 0) difference = -difference; exit !(difference < 1) }'; then
    printf 'Expected portrait heading spacing to be restored after landscape (before x=%s, after x=%s).\n' \
        "${portrait_heading_x:-missing}" \
        "${portrait_after_x:-missing}" >&2
    exit 1
fi

printf 'boostreport TOC and landscape heading tests passed.\n'
