<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="240">
</p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong></p>

<h3 align="center">마음에 든 그림체를 간직하고, 이야기에 또 하나의 결말을 더하세요</h3>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 다운로드</b></a>　·　<a href="docs/guide/ko/quick-start.md"><b>시작하기</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>변경 내역</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>문제 신고</b></a></p>

<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-2366a8?style=flat-square" alt="Windows x64">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-333333?style=flat-square" alt="macOS Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-397464?style=flat-square" alt="MIT"></a>
</p>

**W.O.F NAI Studio**는 Windows와 macOS용 비공식 NovelAI 데스크톱 클라이언트입니다. 캔버스에서 화풍을 비교하고, 로컬 갤러리를 정리하고, Markdown 원고를 다듬을 수 있습니다. 그린 배경과 캐릭터를 게임 공방으로 가져가 독자가 다음 장면을 고르는 이야기로 만들어 보세요.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="무한 캔버스에 캐릭터 설정화와 조명이 다른 그림을 나란히 배치한 모습" width="100%">
</picture>

## 가지고 있는 것부터 시작하세요

| 가지고 있는 것 | 열어 볼 곳 | 처음 해 볼 일 |
| --- | --- | --- |
| 자꾸 다시 보게 되는 그림 | 로컬 갤러리 | 생성 정보가 남은 원본에서 **설정 재사용**을 누르고 날씨만 바꿔 보세요. |
| 좋아하는 작가 태그 | 화풍 탐색 | 인물과 구도, 시드를 고정하고 두 가지 조합을 비교하세요. |
| 쓰다 만 원고 | 스토리 공방 | 폴더를 열고 마음에 걸리는 문단을 골라 수정안을 요청하세요. |
| 첫 문장 | 게임 라이브러리 → 표준 RP | 한 번 선택한 뒤 같은 갈림길로 돌아가 다른 대답을 해 보세요. |

[설치](#install) · [이미지](#images) · [집필](#books) · [게임](#games) · [에이전트](#agents) · [가이드](#guide)

<a id="images"></a>

## 인물을 바꿔도 어제 그 빛을 살릴 수 있을까요?

어제 그 노을은 참조 이미지에서 왔을까요, 마지막에 바꾼 작가 태그의 가중치 덕분이었을까요? 원본과 설정, 다음에도 쓰고 싶은 프롬프트 조각을 함께 보관하세요.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="미리보기가 있는 프롬프트 블록" width="100%"></a><br><sub>미리보기가 있는 프롬프트 블록</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="화풍 탐색의 후보 이미지와 작가별 가중치" width="100%"></a><br><sub>화풍 탐색의 후보 이미지와 작가별 가중치</sub></td>
  </tr>
</table>

1. **프롬프트를 나눠 보세요.** 인물과 조명, 의상을 각각 블록으로 저장합니다. 마음에 드는 조합은 고정하고 의상은 순서대로, 작가는 무작위로 바꿀 수 있습니다. 네거티브 프롬프트와 설정, 여러 미리보기도 보관할 수 있습니다.
2. **화풍을 좁혀 가세요.** 커뮤니티 도감에서 작가를 찾고 태그 순서와 가중치를 조절합니다. 좋아하는 후보를 부모로 고르고 특정 작가를 고정하거나 제외하세요. 이전 세대의 이미지도 다시 조합할 수 있습니다.
3. **캔버스에서 마무리하세요.** 양쪽 패널을 접고 확대해 비교합니다. Vibe Transfer, 정밀 참조, 인페인팅과 업스케일을 지원합니다. 생성 전에 V5 배터리와 예상 사용량을 확인할 수 있습니다. 실제 비용은 서비스 제공자가 정합니다.
4. **나중에 다시 찾으세요.** 갤러리 시간 눈금을 확대해 원하는 날짜로 이동합니다. 로컬 검색 색인을 만들면 설명이나 비슷한 이미지로도 찾을 수 있습니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="작가 도감과 태그 편집" width="100%"></a><br><sub>작가 도감과 태그 편집</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/viewer.webp"><img src="docs/images/readme/en/viewer.webp" alt="원본 확인과 생성 설정 재사용" width="100%"></a><br><sub>원본 확인과 생성 설정 재사용</sub></td>
  </tr>
</table>

<a id="books"></a>

## 7장을 세 번 고쳐도 책장에는 첫 판을 남겨 두세요

스토리 공방에서 로컬 Markdown 폴더를 열면 여러 작품과 줄거리, 설정 자료를 함께 관리할 수 있습니다. 집필과 자료 조사를 나누어 맡기고 원문을 확인하세요.

> “7장에서 주인공이 바다를 본 적이 없다고 말해. 1~3장에서 이 말과 모순되는 부분이 있으면 원문을 인용해 줘. 아직 원고는 손대지 마.”

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="스토리 공방의 작품과 자료" width="100%"></a><br><sub>스토리 공방의 작품과 자료</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="작품별로 표지를 지정한 내 책장" width="100%"></a><br><sub>작품별로 표지를 지정한 내 책장</sub></td>
  </tr>
</table>

원문을 인용하며 대화하고, 장별로 수정 전후를 비교해 반영할 내용을 고릅니다. 저장 전에 디스크의 변경 사항도 확인합니다. 원하는 시점에 책장에 올린 판을 갱신하거나 TXT와 EPUB으로 내보낼 수 있습니다. 책마다 읽던 위치와 책갈피가 저장됩니다. [읽기 화면 보기](docs/images/studio/reading-toc.png)

<a id="games"></a>

## 오전 0시 12분, 무전기에 불이 들어옵니다

《13층 괴담》의 첫 장면입니다. 당직실 창문에 빗물이 흐르고, 책상에는 당직 일지가 펼쳐져 있습니다. 일지를 넘겨 볼까요, 무전기 너머에서 누군가 말을 걸 때까지 기다릴까요?

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="당직실에서 두 가지 행동 중 하나를 고르는 테스트 플레이" width="100%"></a>

**바로 플레이하려면** 게임 라이브러리에서 표준 RP를 엽니다. 자유롭게 시작하거나 캐릭터 카드를 불러오고, 여러 도입부를 직접 쓸 수도 있습니다. NovelAI 또는 Pi를 진행자로 고른 뒤 인물과 세계관 자료를 추가하세요. 저장 지점에 메모를 남기고 새 세계선으로 갈라져 다른 선택을 해 볼 수 있습니다.

**두 갈래를 직접 만들려면** 게임 공방에서 장면을 연결하고 조건, 시간과 결과를 정하세요. 캔버스나 갤러리에서 배경과 캐릭터를 골라 복도에 빗소리를 더합니다. 테스트 플레이에는 별도 사본을 사용합니다. 라이브러리를 갱신하면 새 게임은 새 규칙으로 시작하고 기존 저장 파일은 원래 버전으로 이어집니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="장면의 분기와 결말" width="100%"></a><br><sub>장면의 분기와 결말</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="같은 프로젝트에서 배경과 캐릭터 선택" width="100%"></a><br><sub>같은 프로젝트에서 배경과 캐릭터 선택</sub></td>
  </tr>
</table>

미리 작성한 분기와 로컬 규칙은 오프라인으로도 플레이할 수 있습니다. 게임 패키지에서 제작 메모, 디자이너와의 대화, 개인 저장 파일은 제외됩니다. Windows에서는 스크립트가 들어 있는 [프로젝트 파일](tool/game_workshop/README.md)도 지원합니다. 신뢰할 수 있는 프로젝트만 실행하세요. [세계선 보기](docs/images/studio/game-branches.png) · [다른 장면 보기](docs/images/studio/game-play.png)

<a id="agents"></a>

## 어떤 일을 맡길지 정하세요

이미지 도우미에게 태그 검색이나 프롬프트 정리를 맡길 수 있습니다. 집필, 자료 조사, 게임 디자인 담당에게는 원문 확인이나 수정안, 플레이 가능한 장면을 요청하세요. 작업 권한과 제안 내용을 확인하고 진행합니다. Pi 1.9.0이 포함되어 있습니다.

외부 에이전트는 설정의 브리지 메뉴에서 [전체 작업 공간 안내](docs/external-agent-session-2026-11-13.md)를 복사하거나 한 프로젝트만 선택해 연결합니다. Krita는 별도로 켜고 끌 수 있습니다. 외부 브리지로 이미지 초안을 준비한 뒤 Studio에서 직접 생성을 시작합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="캔버스 옆에서 작업하는 이미지 도우미" width="100%"></a><br><sub>캔버스 옆에서 작업하는 이미지 도우미</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="다시 그릴 영역 지정" width="100%"></a><br><sub>다시 그릴 영역 지정</sub></td>
  </tr>
</table>

<a id="install"></a>

## 다운로드 및 업데이트

[GitHub Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)에서 운영체제에 맞는 파일을 받으세요. 중국어 간체와 번체, 영어, 일본어, 한국어를 지원합니다.

| 운영체제 | 파일명 끝부분 | 사용 방법 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 권장. 현재 사용자 계정에 설치하고 바로 가기를 만듭니다. |
| Windows 10 / 11 x64 | `_Portable.zip` | 별도 폴더에 압축을 풀고 `nai_launcher.exe`를 실행합니다. |
| macOS 13.5 이상, Apple Silicon 및 Intel | `_macOS_3.0.0_Portable.zip` | 응용 프로그램으로 옮기고, 업데이트할 때는 종료 후 Finder에서 교체합니다. |

업데이트 전에 트레이에서도 앱을 완전히 종료하고 외부 원고와 갤러리, 실행 파일 옆의 `user-data/`, `agent-data/`, `text-agent-data/`, `writing-studio-data/` 폴더를 백업하세요. Windows 설치판 및 2.2.4 이후 포터블판은 앱 내 업데이트를 지원합니다. 이전 포터블판은 데이터 폴더를 보존하면서 수동으로 덮어쓰세요. 이전 미리보기 버전의 라이브러리 색인은 마이그레이션 전에 백업됩니다. [이전 안내](CHANGELOG.md#300---2026-12-16)

macOS 데이터는 Application Support에 저장됩니다. 아직 Apple 공증을 받지 않았습니다. 처음 열 때 차단되면 출처와 SHA-256을 확인한 뒤 시스템 설정 → 개인정보 보호 및 보안에서 열기 옵션을 확인하세요. Windows에서도 알 수 없는 게시자 경고가 표시될 수 있습니다.

Studio는 NovelAI와 독립된 프로젝트입니다. 로컬 정리와 독서는 게스트 모드로 이용할 수 있습니다. 온라인 생성에는 본인 계정이나 호환 서비스가 필요하며 요금이 발생할 수 있습니다. 프롬프트, 첨부 파일, 원고 일부가 선택한 서비스로 전송될 수 있습니다. [NovelAI 이용 약관](https://novelai.net/terms)과 해당 서비스의 데이터 정책을 확인하세요.

<a id="guide"></a>

## 가이드와 빌드

[시작하기](docs/guide/ko/quick-start.md) · [블록](docs/guide/ko/blocks.md) · [화풍 탐색](docs/guide/ko/style-explore.md) · [번역](docs/guide/ko/translation.md) · [태그 위키](docs/guide/ko/tags-wiki.md) · [로컬 검색](docs/guide/ko/rag.md) · [NAI Agent](docs/guide/ko/nai-agent.md) · [캔버스](docs/guide/ko/canvas.md) · [갤러리](docs/guide/ko/gallery.md) · [이미지 도구](docs/guide/ko/image-tools.md) · [FAQ](docs/guide/ko/faq.md)

Git LFS와 Flutter 3.47.7을 사용합니다. Windows에는 Visual Studio 2022의 C++ 데스크톱 개발 도구와 NuGet도 필요합니다. [개발 가이드](DEVELOPMENT.md)

<sub>화면은 3.0의 Flutter 구성 요소를 데모 데이터로 렌더링했습니다. 작가명, 프롬프트, 잔액과 대화는 예시입니다. 집필 및 게임 화면은 중국어로 표시됩니다.</sub>

## 기여자와 라이선스

[Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)(MIT)에서 분기해 독립적으로 개발하는 프로젝트입니다. macOS 지원, 갤러리와 이미지 생성 개선, 테스트에 기여한 [Miint-Sunny](https://github.com/Miint-Sunny) 님께 감사드립니다. 문제는 [이 저장소](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)에 알려 주세요.

화풍 선별은 [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)(GPL-3.0)의 아이디어를 참고해 Dart로 독립 구현했습니다. 도감을 정리한 QuickTagCloud 커뮤니티에 감사드립니다. 도우미는 [Pi](https://github.com/earendil-works/pi)(MIT)를 사용합니다. [MIT 라이선스](LICENSE) · [데이터, 글꼴 및 구성 요소 고지](THIRD_PARTY_NOTICES.md)
