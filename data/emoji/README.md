# English emoji keywords

`en.tsv` contains the emoji and lowercase English `default` annotations from [Unicode CLDR JSON 48.0.0](https://github.com/unicode-org/cldr-json/blob/48.0.0/cldr-json/cldr-annotations-full/annotations/en/annotations.json). Each line holds a glyph, a tab and the keywords separated by ` | `. Rust joins these annotations to the emoji catalog at first use. The [Unicode License](LICENSE) is also included in the macOS bundle.

`symbols.tsv` contains the glyph and lowercase Unicode name for named characters in symbol and punctuation categories from [Unicode 17.0.0](https://www.unicode.org/Public/17.0.0/ucd/UnicodeData.txt). The optional third field adds CLDR English names and keywords plus common Mac keyboard and arrow names. The picker preserves distinct text and emoji presentation forms.
