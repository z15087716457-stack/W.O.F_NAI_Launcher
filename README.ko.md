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

**[프롬프트 블록](docs/guide/ko/blocks.md)**　캐릭터, 옷, 동작, 배경은 물론 화풍까지 따로 저장할 수 있습니다. 마음에 드는 부분은 그대로 두고 나머지는 차례로 바꾸거나 운에 맡겨도 됩니다.

- **한 사람에게 여러 벌을, 같은 옷을 여러 사람에게.** 한 소녀에게 야구 점퍼와 드레스, 헐렁한 우비를 입히면 의상 설정집 한 쪽이 완성됩니다. 반대로 내 캐릭터들에게 똑같은 앞치마를 입혀 나란히 놓으면 카페 벽에 걸린 직원 소개 사진 같아집니다.
- **여행 사진 속 깜짝 손님.** 아침엔 꽃시장, 오후엔 바닷가, 밤엔 기차를 타는 일정입니다. 날씨는 그때그때 달라지고 가끔 치즈 고양이가 사진에 찍힙니다. 그 고양이가 소녀를 따라 막차에 올라탄다면 다음 장면이 궁금해지겠죠.
- **이야기의 첫 장면을 뽑기로.** 직업과 장소, 행동을 하나씩 뽑았더니 ‘기사’, ‘한밤중 편의점’, ‘어묵 고르기’가 나왔습니다. 철제 장갑을 낀 채 집게로 어묵을 집으려는 모습이 벌써 눈에 그려집니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="태그 검색, 관련 단어와 예시" width="100%"></a><br><sub>태그 검색, 관련 단어와 예시</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="미리보기가 있는 블록 보관함" width="100%"></a><br><sub>미리보기가 있는 블록 보관함</sub></td>
  </tr>
</table>

<a id="styles"></a>

## 화풍 탐색으로 눈에 쏙 드는 그림 찾기

한 작가의 선과 다른 작가의 색감이 마음에 드나요? [법전 도감](docs/guide/ko/codex.md)에서 예시를 보고 두 작가 태그를 섞어 각자의 비중을 조절할 수 있습니다. 이름을 몰라도 [화풍 탐색](docs/guide/ko/style-explore.md)에서 좋아하는 그림 몇 장을 고르면 Studio가 그 그림에 쓰인 작가 태그로 새 조합을 만듭니다.

- **같은 바닷가, 세 가지 분위기.** 해변에 앉은 소녀를 은은한 수채화로 그리면 여행 일기 한 쪽처럼 보입니다. 굵은 선과 선명한 색을 쓰면 여름 탄산음료 광고가 되고, 짙은 파랑과 보라를 두껍게 칠하면 음반 표지 같은 느낌이 납니다.
- **몇 번을 골라도 첫 그림이 생각날 때.** 첫 그림은 머리끝에 비친 빛이 예뻤고 나중에 나온 그림은 노을이 근사합니다. 두 그림을 함께 다시 골라 작가 태그를 새로 섞을 수 있습니다. 특히 좋아하는 작가 한 명은 계속 두고 함께할 작가만 바꾸는 재미도 있습니다.
- **나만의 화풍 앨범.** ‘뭘 그려도 옛날 영화처럼’, ‘복슬복슬한 동물엔 이게 딱’. 좋아하는 조합을 미리보기와 함께 블록으로 저장해 두면 새 캐릭터가 생겼을 때 그림을 넘겨 보며 어울리는 화풍을 고를 수 있습니다.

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
