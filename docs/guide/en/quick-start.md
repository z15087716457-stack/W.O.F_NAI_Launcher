[Home](../../../README.en-US.md)　/　[All guides](README.md)

<p align="center"><a href="../zh-CN/quick-start.md">简体中文</a> · <a href="../zh-TW/quick-start.md">繁體中文</a> · <strong>English</strong> · <a href="../ja/quick-start.md">日本語</a> · <a href="../ko/quick-start.md">한국어</a></p>

# Install and generate

Make two images. The first checks your account and save location. Reuse it for a second version with different weather.

## 1　Download and install

**[Download release](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| Platform | Filename ends in | Installation |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | Recommended. Installs for the current user and creates shortcuts. |
| Windows 10 / 11 x64 | `_Portable.zip` | Extract to a dedicated folder and run `nai_launcher.exe`. |
| macOS 13.5+, Apple silicon and Intel | `_macOS_3.0.0_Portable.zip` | Move the app to Applications. Quit and replace it in Finder to update. |

Upgrading? Follow the [backup steps](faq.md) first. If the OS warns you on launch, check the download source and checksum.

## 2　Connect an image service

- **NovelAI** · Sign in or create a Persistent Token in your NovelAI account settings and paste it into the sign-in screen. Keep it out of chats and screenshots.

- **Compatible service** · Use its endpoint and credentials. The NovelAI estimate may differ from your provider’s bill.

- **Guest** · Skip sign-in to explore the [wiki](tags-wiki.md) or [gallery](gallery.md). Connect an account before generating online.

## 3　Make a station scene in the rain

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/readme/en/hero-dark.webp">
  <img src="../../../docs/images/readme/en/hero.webp" alt="Image generation and infinite canvas" width="100%">
</picture>

**1.** Open the generation page. Select an available V5 or V4.5 model, a preset size and one image. Paste this into the base prompt and leave character fields empty.

~~~text
train station, night, rain, empty platform, streetlight, reflection, wide shot
~~~

**2.** Check estimated usage and available credit near Generate. When ready, click Generate. Once the result appears on the canvas, open it from history on the right.

**3.** Check Storage & Gallery for the save folder. Open the original in Local Gallery, reuse the parameters and replace `rain` with `snow`. Check the new estimate before sending. Keep the original file, since a screenshot generally lacks these settings.

## Learn three controls before spending credits

In guest mode, add a small image folder and try date filters and side-by-side comparison. Look up `train station` in the wiki and collect platform, reflection and bench tags in a block. Insert it and switch between Fixed and Random. Leave Generate untouched for this exercise.

## Try a short exercise

Make the first image retrievable. Try a yellow coat at an empty stop. Note model, dimensions and single-image estimate beforehand. Find the original in today’s gallery, verify the seed in the side panel and return to generation. This gives you a way back even if you forget the prompt.

[Creative Lab](../../lab/en/README.md) · [08 Camera](../../lab/en/08-camera.md) · [10 Color](../../lab/en/10-palette.md)

**Next**　[Generation settings and characters](generation.md) · [Local Gallery and parameter reuse](gallery.md) · [Costs, backups and troubleshooting](faq.md)

---

[Home](../../../README.en-US.md)　/　[All guides](README.md)
