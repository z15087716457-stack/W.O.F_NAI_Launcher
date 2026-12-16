[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/faq.md">简体中文</a> · <a href="../zh-TW/faq.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/faq.md">日本語</a> · <a href="../ko/faq.md">한국어</a></p>

# Costs, backups and troubleshooting

## What should I back up before upgrading?

**1.** Save work and quit fully, including the tray. On Windows, copy the folders below if present beside the program. On macOS, back up the app data under Application Support in your user Library.

~~~text
user-data/
agent-data/
text-agent-data/
writing-studio-data/
~~~

**2.** Copy custom image folders, external Markdown, workspaces and media separately. Open a copied original and chapter to verify them. Keep the backup, especially before running an older uninstaller.

**3.** Older libraries get an index backup before migration to v12. An older app may not read the upgraded database. Keep matching copies of the database, media and manuscripts for a rollback.

## Which package and update path?

**[Download release](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| Platform | Filename ends in | Installation |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | Recommended. Installs for the current user and creates shortcuts. |
| Windows 10 / 11 x64 | `_Portable.zip` | Extract to a dedicated folder and run `nai_launcher.exe`. |
| macOS 13.5+, Apple silicon and Intel | `_macOS_3.0.0_Portable.zip` | Move the app to Applications. Quit and replace it in Finder to update. |

Windows Setup and Portable from 2.2.4 support in-app updates. Update earlier portable copies manually and preserve the data folders. To migrate an old Windows folder, preview paths in backup and reset settings. On macOS, quit and replace the app in Finder.

Windows may display an unknown publisher. The Mac build is not Apple-notarized. Check the repository, version, filename and matching SHA-256 on the release page. Stop if the digest differs.

## Why did the cost or batch limit change?

Check model, resolution, steps, count and reference encoding. Size affects the batch cap. Watch the V5 battery and prompts to switch to Anlas. Compatible providers set their own rates. Translation and assistants may cost extra. Local upscaling and indexing use no Anlas.

<a href="../../../docs/images/readme/en/stats.webp"><img src="../../../docs/images/readme/en/stats.webp" alt="Usage statistics" width="100%"></a>

## What if sign-in or generation stalls?

Check the account, endpoint and network for the affected service. After a timeout, check history and provider usage before retrying. Generation sends prompts and active images. Online search sends queries. Remote assistants receive the context you share.

For [GitHub Issues](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues), include version, OS, package type, reproduction steps and a redacted error. Remove tokens, keys, personal paths and private images or manuscripts.

## How to report a reproducible problem

A sample report could read “Windows Portable 3.0. Import a PNG, choose prompts, leave seed unchecked. After import the seed changed.” State how often it occurs and on which model. This is an illustration of a report. A sanitized sample is enough if it reproduces the issue.

## Try a short exercise

Spot-check a backup without replacing originals. Open a copied PNG and a manuscript in a separate location. Verify dimensions, readable text and external image files. Record app version and backup date. For billing retain time and service records, redacting accounts and keys before sharing.

[Creative Lab](../../lab/en/README.md) · [23 Habits](../../lab/en/23-habits.md) · [28 Curator](../../lab/en/28-curator.md)

**Next**　[Install and generate](quick-start.md) · [Local Gallery and parameter reuse](gallery.md) · [NAI Agent for images](nai-agent.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
