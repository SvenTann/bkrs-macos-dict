# bkrs-macos-dict

[中文说明](README.zh.md)

Turn the daily [bkrs.info](https://bkrs.info) Chinese↔Russian dictionary dumps
into native macOS `Dictionary.app` dictionaries — with one important upgrade:
**Russian word-form search**. Look up any inflected form of a Russian word
(any case, any conjugation) directly from system-wide "Look Up" (three-finger
tap / Force Touch / Control+Command+D), not just its dictionary (citation)
form.

Two dictionaries are built:

- **БРуКС** (Russian → Chinese) — the one most people actually want: read a
  Russian article, select any word form, get the Chinese meaning.
- **大БКРС** (Chinese → Russian)

## Why

Existing third-party `.dictionary` packages for 大БКРС/БРуКС (the ones
floating around forums, last updated ~2016) have two problems: they're stale,
and — more importantly for Russian — the system-wide word lookup only ever
matches a word's dictionary form. Russian is a heavily inflected language;
almost every word you actually encounter in running text is *not* its
citation form. Selecting an inflected word and getting "no results" defeats
the point of instant lookup.

This tool fixes both: it always builds from bkrs.info's daily dump, and for
Russian headwords it uses [pymorphy3](https://github.com/no-plagiarism/pymorphy3)
to generate every case/tense/number form of the word ahead of time and
registers each form as an index alias pointing back to the dictionary entry.

## Requirements

- macOS
- Xcode Command Line Tools (`xcode-select --install`)
- Python 3

## Install

```bash
git clone https://github.com/<your-username>/bkrs-macos-dict.git
cd bkrs-macos-dict
./install.sh
```

By default this builds and installs both dictionaries. Options:

```bash
./install.sh --bruks         # Russian -> Chinese only (recommended if you only need one)
./install.sh --bkrs          # Chinese -> Russian only
./install.sh --no-inflect    # skip Russian word-form expansion (faster, smaller, dictionary-form-only)
```

The whole thing (download, convert, compile, install) takes about 15–25
minutes, most of which is Apple's own dictionary index compiler chewing
through a few hundred thousand to a few million entries. This is normal —
don't interrupt it partway through.

After it finishes, open `Dictionary.app` → Settings → Dictionaries and make
sure the new dictionaries are checked. Manual search in Dictionary.app works
immediately.

**Important**: the system-wide "Look Up" gesture (three-finger tap / Force
Touch) is served by a separate background process
(`com.apple.DictionaryServiceHelper`) with its own cache, which does not
always refresh just from restarting Dictionary.app. If Look Up still shows
stale/no results after installing, **log out and log back in once** (or
restart). This is a one-time step after (re-)installing.

## Updating

bkrs.info publishes a fresh dump every day. Just re-run `./install.sh` — it
downloads the current day's data and rebuilds from scratch. There is no
incremental update; each run is a clean build.

## How it works

`dsl_to_apple_dict.py` is a standalone converter from DSL (the Lingvo/ABBYY
text dictionary format bkrs.info exports) to the XML format Apple's
[Dictionary Development Kit](https://github.com/nanoskript/dictionary-development-kit)
compiles into a `.dictionary` bundle. It can be used on its own:

```bash
python3 dsl_to_apple_dict.py input.dsl output.xml --title "My Dictionary" [--limit 500] [--inflect-ru]
```

- `--limit N` — only convert the first N entries (useful for a quick smoke
  test before committing to a multi-million-entry conversion)
- `--inflect-ru` — for dictionaries with Russian headwords: generate all
  inflected forms per word via pymorphy3 and add them as extra index entries

`install.sh` wraps this with the rest of the pipeline: fetching Apple's
Dictionary Development Kit, generating a `Makefile`/`Info.plist` (with the
`DCSDictionaryLanguages`/`DCSDictionaryPrimaryLanguage` keys needed for the
system Look Up service to consider the dictionary a candidate for
Russian/Chinese text — easy to miss, since the DDK's own sample `Info.plist`
doesn't include them), compiling, and installing to
`~/Library/Dictionaries/`.

This is a generic DSL→Apple-Dictionary converter under the hood — it isn't
bkrs.info-specific and should work on other Lingvo DSL dictionaries with
similar tag conventions (`[b] [i] [u] [c] [sup] [sub] [ref] [url] [p] [t]
[m0]-[m9] [*] [ex] [']`), though the daily-download and language-code parts of
`install.sh` are wired specifically for bkrs.info's Chinese↔Russian dumps.

## Data source & license

This repository contains no dictionary data — `install.sh` downloads it
directly from bkrs.info at install time. Per bkrs.info's own download page:

> Использование баз: базы можно использовать свободно в любых целях. Можно
> указать данный сайт как источник.
>
> (Use of the databases: the databases may be used freely for any purpose.
> You may credit this site as the source.)

Confirmed with a bkrs.info moderator on their forum before publishing this
tool. All credit for the dictionary content itself goes to the bkrs.info
community — this repo is just a converter.

The code in this repository (`dsl_to_apple_dict.py`, `install.sh`) is MIT
licensed, see [LICENSE](LICENSE).
