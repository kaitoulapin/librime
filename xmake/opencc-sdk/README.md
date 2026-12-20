# OpenCC SDK data supplement

The Xmake OpenCC package installs only the default OpenCC data set. The
legacy Windows dependency SDK also shipped the Hong Kong, regional-phrase and
compatibility dictionaries below. These generated data files are from OpenCC
1.1.9 and are copied into the staged `share/opencc` directory by the Windows
packaging workflow.

Source data and conversion definitions:
<https://github.com/BYVoid/OpenCC/tree/ver.1.1.9/data>

The files retain their upstream names and contents; `hk2sp.json` and
`s2hkp.json` configure the regional conversion variants, and the `.ocd2`
files are the compiled dictionaries they reference.
