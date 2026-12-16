<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong></p>

<h1 align="center">NovelAI 이미지 생성 런처</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 다운로드</b></a>　·　<a href="docs/guide/ko/README.md"><b>튜토리얼 목차</b></a>　·　<a href="docs/guide/ko/quick-start.md"><b>첫 이미지</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>변경 내역</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>문제 신고</b></a></p>

**W.O.F NAI Studio**는 Windows와 macOS에서 NovelAI로 그림을 만드는 비공식 앱입니다. 한 화면에서 프롬프트를 쓰고 화풍을 찾고 여러 그림을 비교하며 세부를 다듬을 수 있습니다. 마음에 드는 캐릭터와 화풍은 저장해 다음 그림에도 쓸 수 있습니다.

온라인 생성에는 본인의 NovelAI 계정이나 호환 서비스가 필요합니다. 생성 전에 예상 비용을 확인할 수 있습니다.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="이미지 생성과 무한 캔버스" width="100%">
</picture>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

<a id="ideas"></a>

<a id="images"></a>

## 캐릭터 하나로 시리즈 그리기

**장면 묘사하기**　몇 글자만 입력해도 [태그와 예시](docs/guide/ko/tags-wiki.md)를 찾고 프롬프트 옆에 [번역](docs/guide/ko/translation.md)을 표시할 수 있습니다. 비 오는 정류장에서는 [인물별로 외모와 동작, 위치를 지정해](docs/guide/ko/generation.md) 왼쪽 사람은 우산을 들고 오른쪽 사람은 비를 피해 달려오게 합니다.

<a id="mixes"></a>

**옷과 배경 바꾸기**　머리 모양과 눈, 머리핀을 [프롬프트 블록](docs/guide/ko/blocks.md)으로 저장하면 한 번에 불러올 수 있습니다. 의상은 차례로 바꾸고 날씨는 무작위로 골라 보세요. 여행 엽서 중 가장 마음에 드는 한 장은 바닷가에 눈이 내린 날일지도 모릅니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="태그 검색, 관련 단어와 예시" width="100%"></a><br><sub>태그 검색, 관련 단어와 예시</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="미리보기가 있는 블록 보관함" width="100%"></a><br><sub>미리보기가 있는 블록 보관함</sub></td>
  </tr>
</table>

<a id="styles"></a>

## 마음에 드는 화풍을 찾아 저장하기

한 작가의 선과 다른 작가의 색감이 마음에 드나요? [법전 도감](docs/guide/ko/codex.md)에서 예시를 보며 두 작가 태그를 섞고 비중을 조절해 같은 캐릭터의 인상이 어떻게 달라지는지 볼 수 있습니다.

작가 이름을 몰라도 [화풍 탐색](docs/guide/ko/style-explore.md)에서 마음에 드는 그림 몇 장을 고르면 그 그림에 쓰인 작가 태그로 새 조합을 제안합니다. 좋은 조합에 미리보기를 붙여 저장하면 다음에는 그림을 보고 고를 수 있습니다.

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="연녹색 유적과 작은 인물" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="남색 물가와 흰옷" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="분홍 배경과 원근" width="100%"></a></td>
  </tr>
</table>

<p align="center"><sub>Studio에 포함된 화풍 예시</sub></p>

<a id="archive"></a>

<a id="editing"></a>

## 그림 고르기, 수정하기, 이어 그리기

**나란히 비교하기**　[무한 캔버스](docs/guide/ko/canvas.md)에 마음에 드는 한 장을 고정하고 새 그림을 옆에 둡니다. 축소하면 전체 배색을, 확대하면 눈빛과 머리카락을 비교할 수 있습니다.

**좋은 부분 남기기**　[참조 이미지](docs/guide/ko/references.md)로 캐릭터의 인상을 유지하거나 손만 다시 그릴 수 있습니다. 세로 그림의 [양옆을 채워 배경화면을 만들거나 배경을 지워 게임 캐릭터로 쓸 수 있습니다](docs/guide/ko/image-tools.md).

**예전 그림 찾기**　갤러리 색인을 만들면 ‘밤에 불이 켜진 편의점’ 같은 문장이나 채팅에 남은 작은 그림으로 [비슷한 그림을 찾을 수 있습니다](docs/guide/ko/rag.md). 원본에 프롬프트와 설정이 남아 있으면 [생성 화면으로 불러옵니다](docs/guide/ko/gallery.md).

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="부분 수정 편집기" width="100%"></a><br><sub>부분 수정 편집기</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/viewer.webp"><img src="docs/images/readme/en/viewer.webp" alt="큰 화면의 설정과 재사용 버튼" width="100%"></a><br><sub>큰 화면의 설정과 재사용 버튼</sub></td>
  </tr>
</table>

<a id="assistant"></a>

<a id="stories"></a>

## 그림 속 인물에게 이야기 만들어 주기

**다음 장면 구상하기**　역으로 뛰어 들어가는 소녀와 막차에 탄 소녀를 그렸다면 그사이에 얼마나 급했는지 보여 주는 장면을 [NAI Agent](docs/guide/ko/nai-agent.md)에게 부탁해 프롬프트로 받아 보세요. 벤치에 두고 온 우산에서 물이 뚝뚝 떨어지는 그림 한 장이면 충분할지도 모릅니다.

**소설과 게임 만들기**　그 우산을 주운 사람은 누구일까요? [이야기 공방](docs/guide/ko/writing.md)에서 이어 쓰고 개인 서재에서 읽을 수 있습니다. [게임 공방](docs/guide/ko/games.md)에 역 배경과 캐릭터를 넣고 대사와 소리를 붙여 주인을 찾을지 분실물 센터에 맡길지 플레이어가 고르게 할 수도 있습니다.

<sub>AI 도우미는 별도 모델 서비스에 연결하며 비용은 해당 서비스에 따릅니다.</sub>

<a id="desktop"></a>

<a id="guide"></a>

<a id="install"></a>

## 다운로드와 시작 방법

**[정식 버전 다운로드](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**　·　[비용, 백업과 문제 해결](docs/guide/ko/faq.md)　·　[소스 빌드](DEVELOPMENT.md)

Windows 10 / 11 x64는 설치형과 포터블 버전을 제공합니다. macOS 13.5 이상에서는 Apple Silicon과 Intel을 지원합니다. Mac 앱은 아직 Apple 공증을 받지 않았으니 처음 열기 전에 출처와 체크섬을 확인하세요.

## 기여자와 라이선스

[Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)(MIT)에서 분기해 독립적으로 개발하는 프로젝트입니다. macOS 지원, 갤러리와 이미지 생성 개선, 테스트에 기여한 [Miint-Sunny](https://github.com/Miint-Sunny) 님께 감사드립니다. 문제는 [이 저장소](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)에 알려 주세요.

화풍 선별은 [PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)(GPL-3.0)의 아이디어를 참고해 Dart로 독립 구현했습니다. 도감을 정리한 QuickTagCloud 커뮤니티에 감사드립니다. 도우미는 [Pi](https://github.com/earendil-works/pi)(MIT)를 사용합니다. [MIT 라이선스](LICENSE) · [데이터, 글꼴 및 구성 요소 고지](THIRD_PARTY_NOTICES.md)
