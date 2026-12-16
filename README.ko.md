<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong></p>

<h1 align="center">NovelAI 이미지 생성 런처</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 다운로드</b></a>　·　<a href="docs/guide/ko/README.md"><b>튜토리얼 목차</b></a>　·　<a href="docs/guide/ko/quick-start.md"><b>첫 이미지</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>변경 내역</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>문제 신고</b></a></p>

**W.O.F NAI Studio**는 Windows와 macOS용 비공식 NovelAI 이미지 생성 클라이언트입니다. 한 창에서 프롬프트 작성, 작가 태그 조합, 캐릭터 참조, 부분 수정, 원본 정리를 할 수 있습니다.

**처음이라면**　온라인 생성에는 본인의 NovelAI 계정이나 호환 서비스가 필요합니다. 게스트로도 갤러리 탐색, 태그 조회, 블록 정리가 가능합니다.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="이미지 생성과 무한 캔버스" width="100%">
</picture>

<p align="center"><sub>왼쪽에서 모델·프롬프트·인물을 설정하고, 가운데에서 결과를 비교하고, 오른쪽에서 기록을 확인합니다.</sub></p>

## 주요 이미지 생성 기능

| 기능 | 할 수 있는 일 |
| --- | --- |
| **[텍스트 생성과 인물](docs/guide/ko/generation.md)** | V5 또는 V4.5에서 배경과 각 인물의 외모, 동작, 위치를 구분합니다. 전송 전 예상 비용도 확인합니다. |
| **[프롬프트와 블록](docs/guide/ko/blocks.md)** | 태그 자동 완성, 뜻 확인, 번역, 가중치 조절을 지원합니다. 인물·의상·배경을 따로 저장해 고정, 순차, 무작위로 조합합니다. |
| **[작가 조합과 화풍 탐색](docs/guide/ko/style-explore.md)** | 예시를 보고 여러 작가 태그를 조합합니다. 결과를 골라 작가를 고정하거나 제외하고 다음 시안을 만듭니다. |
| **[참조와 보정](docs/guide/ko/references.md)** | 밑그림의 구도를 활용하고 V4·V4.5의 Vibe로 색감을, 정밀 참조로 인물이나 의상을 지정합니다. 부분 수정, 선화 추출, 배경 제거, 확대도 가능합니다. |
| **[캔버스와 갤러리](docs/guide/ko/gallery.md)** | 여러 결과를 나란히 비교하고 날짜, 프롬프트, 유사 이미지로 원본을 찾습니다. 생성 정보가 있으면 설정을 불러옵니다. |
| **[NAI Agent](docs/guide/ko/nai-agent.md)** | 태그 조사, 긴 프롬프트 정리, 여러 컷의 구성을 요청합니다. 변경 사항과 클라우드 작업 비용을 검토할 수 있습니다. |

## 텍스트로 그리기, 인물 배치와 번역

**비 오는 밤 기차를 기다리는 두 사람 그리기.** 기본 칸에 역, 날씨, 인원과 구도를 적습니다. 왼쪽 인물에는 빨간 코트, 오른쪽 인물에는 파란 우산을 넣고 위치를 드래그합니다. 낯선 태그는 뜻, 관련 단어, 예시를 보거나 번역문을 원문과 함께 확인합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="태그 검색, 관련 단어와 예시" width="100%"></a><br><sub>태그 검색, 관련 단어와 예시</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/translation.webp"><img src="docs/images/readme/en/translation.webp" alt="프롬프트 번역" width="100%"></a><br><sub>프롬프트 번역</sub></td>
  </tr>
</table>

[생성 설정과 다인 구도](docs/guide/ko/generation.md) · [자동 완성과 태그 백과](docs/guide/ko/tags-wiki.md) · [프롬프트 번역](docs/guide/ko/translation.md)

## 블록과 화풍 탐색

**같은 인물에게 옷 세 벌 입혀 보기.** 외모는 고정 블록에 넣고 비옷, 스웨터, 교복은 순서 블록에 넣습니다. 요청마다 의상이 바뀝니다. 화풍을 비교할 때는 옷을 잠그고 작가 블록을 무작위로 바꿉니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="미리보기가 있는 블록 보관함" width="100%"></a><br><sub>미리보기가 있는 블록 보관함</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="법전 도감과 태그 중계 도크" width="100%"></a><br><sub>법전 도감과 태그 중계 도크</sub></td>
  </tr>
</table>

**마음에 드는 작가 조합 저장하기.** 법전 도감에서 작가 태그를 중계 도크로 보내 가중치를 조절합니다. 시드를 고정해 비교하고 선호하는 결과로 다음 세대를 만듭니다. 작가 태그, 네거티브 프롬프트와 설정을 화풍 블록에 함께 저장합니다.

<a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="후보, 세대와 작가 가중치" width="100%"></a>

[프롬프트 블록](docs/guide/ko/blocks.md) · [법전 도감과 온라인 갤러리](docs/guide/ko/codex.md) · [화풍 탐색과 선발](docs/guide/ko/style-explore.md)

## 참조 이미지, 부분 수정과 확대

**캐릭터를 유지하고 겉옷 바꾸기.** V5에서 인물 설정화와 의상 자료를 따로 지정합니다. 소매만 고치려면 그 부분을 마스킹하고 다시 그린 뒤 스페이스로 원본과 비교합니다. 완성본은 로컬 또는 클라우드에서 확대합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/refs-precise.webp"><img src="docs/images/readme/en/refs-precise.webp" alt="정밀 참조 유형과 강도" width="100%"></a><br><sub>정밀 참조 유형과 강도</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="부분 수정 편집기" width="100%"></a><br><sub>부분 수정 편집기</sub></td>
  </tr>
</table>

[이미지 기반 생성, Vibe와 정밀 참조](docs/guide/ko/references.md) · [부분 다시 그리기, 감독 도구와 확대](docs/guide/ko/image-tools.md) · [무한 캔버스와 기록](docs/guide/ko/canvas.md)

## 지난 이미지와 생성 설정 활용

**예전 그림에서 이어 그리기.** 날짜로 이동하거나 로컬 색인에서 비슷한 그림을 찾습니다. 원본의 생성 정보를 불러온 뒤 도우미에게 조명 세 가지를 요청하고 차이를 확인해 하나를 적용합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gallery.webp"><img src="docs/images/readme/en/gallery.webp" alt="로컬 갤러리와 설정 재사용" width="100%"></a><br><sub>로컬 갤러리와 설정 재사용</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="캔버스 옆 이미지 도우미" width="100%"></a><br><sub>캔버스 옆 이미지 도우미</sub></td>
  </tr>
</table>

[로컬 갤러리와 설정 재사용](docs/guide/ko/gallery.md) · [로컬 의미 검색과 유사 이미지 찾기](docs/guide/ko/rag.md) · [이미지 도우미 NAI Agent](docs/guide/ko/nai-agent.md)

## 추가 기능

3.0에서는 마크다운 편집, 개인 서재, EPUB 내보내기도 지원합니다. 직접 만든 인물과 배경으로 저장 가능한 분기 이야기를 만들 수 있습니다.

[글쓰기와 개인 서재](docs/guide/ko/writing.md) · [게임 라이브러리와 제작](docs/guide/ko/games.md)

<a id="guide"></a>

## 튜토리얼 목차

**[전체 튜토리얼과 추천 순서](docs/guide/ko/README.md)**

| 기능 | 튜토리얼 |
| --- | --- |
| **첫 이미지 만들기** | [설치와 첫 생성](docs/guide/ko/quick-start.md) · [생성 설정과 다인 구도](docs/guide/ko/generation.md) · [무한 캔버스와 기록](docs/guide/ko/canvas.md) |
| **프롬프트와 화풍** | [자동 완성과 태그 백과](docs/guide/ko/tags-wiki.md) · [프롬프트 번역](docs/guide/ko/translation.md) · [프롬프트 블록](docs/guide/ko/blocks.md) · [법전 도감과 온라인 갤러리](docs/guide/ko/codex.md) · [화풍 탐색과 선발](docs/guide/ko/style-explore.md) |
| **참조, 보정과 작품 관리** | [이미지 기반 생성, Vibe와 정밀 참조](docs/guide/ko/references.md) · [부분 다시 그리기, 감독 도구와 확대](docs/guide/ko/image-tools.md) · [로컬 갤러리와 설정 재사용](docs/guide/ko/gallery.md) · [로컬 의미 검색과 유사 이미지 찾기](docs/guide/ko/rag.md) |
| **도우미와 추가 작업 공간** | [이미지 도우미 NAI Agent](docs/guide/ko/nai-agent.md) · [글쓰기와 개인 서재](docs/guide/ko/writing.md) · [게임 라이브러리와 제작](docs/guide/ko/games.md) |
| **업데이트와 문제 해결** | [비용, 백업과 문제 해결](docs/guide/ko/faq.md) |

<a id="install"></a>

## 다운로드 및 업데이트

**[정식 버전 다운로드](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**　·　[비용, 백업과 문제 해결](docs/guide/ko/faq.md)

| 운영체제 | 파일명 끝부분 | 사용 방법 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 권장. 현재 사용자 계정에 설치하고 바로 가기를 만듭니다. |
| Windows 10 / 11 x64 | `_Portable.zip` | 별도 폴더에 압축을 풀고 `nai_launcher.exe`를 실행합니다. |
| macOS 13.5 이상, Apple Silicon 및 Intel | `_macOS_3.0.0_Portable.zip` | 응용 프로그램으로 옮기고, 업데이트할 때는 종료 후 Finder에서 교체합니다. |

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

Git LFS와 Flutter 3.47.7을 사용합니다. Windows에는 Visual Studio 2022의 C++ 데스크톱 개발 도구와 NuGet도 필요합니다. [개발 가이드](DEVELOPMENT.md)

## 기여자와 라이선스

[Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)(MIT)에서 분기해 독립적으로 개발하는 프로젝트입니다. macOS 지원, 갤러리와 이미지 생성 개선, 테스트에 기여한 [Miint-Sunny](https://github.com/Miint-Sunny) 님께 감사드립니다. 문제는 [이 저장소](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)에 알려 주세요.

화풍 선별은 [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)(GPL-3.0)의 아이디어를 참고해 Dart로 독립 구현했습니다. 도감을 정리한 QuickTagCloud 커뮤니티에 감사드립니다. 도우미는 [Pi](https://github.com/earendil-works/pi)(MIT)를 사용합니다. [MIT 라이선스](LICENSE) · [데이터, 글꼴 및 구성 요소 고지](THIRD_PARTY_NOTICES.md)
