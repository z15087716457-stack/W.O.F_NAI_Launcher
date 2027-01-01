<p align="center">
  <img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="300">
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="README.zh-TW.md">繁體中文</a> ·
  <a href="README.en-US.md">English</a> ·
  <a href="README.ja.md">日本語</a> ·
  <strong>한국어</strong>
</p>

<h1 align="center">NovelAI 이미지 생성 런처</h1>

<h3 align="center">한 장의 그림에서 한 권의 책으로, 직접 플레이하는 이야기로</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C&color=2f80ed" alt="다운로드"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/%EC%9D%B8%ED%84%B0%ED%8E%98%EC%9D%B4%EC%8A%A4%20%EC%96%B8%EC%96%B4-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="5가지 인터페이스 언어">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center"><a href="#install"><b>3.5 다운로드</b></a>　·　<a href="#start"><b>첫 이미지</b></a>　·　<a href="#ideas"><b>주요 기능</b></a>　·　<a href="#guide"><b>튜토리얼 목차</b></a>　·　<a href="CHANGELOG.md#350---2027-01-01"><b>변경 기록</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>문제 신고</b></a></p>

**W.O.F NAI Studio**는 Windows와 macOS용 비공식 NovelAI 이미지 생성 앱입니다. 왼쪽에서 프롬프트와 모델, 참조 이미지를 정하고 가운데 무한 캔버스에서 결과를 비교하며 오른쪽에서 기록을 봅니다. 자주 쓰는 캐릭터와 화풍은 블록으로 저장해 다시 꺼내 쓸 수 있습니다.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="이미지 생성과 무한 캔버스" width="100%">
</picture>

> NovelAI와 무관한 비공식 프로젝트입니다. 본인의 NovelAI 계정을 사용하고 [NovelAI 이용약관](https://novelai.net/terms)을 준수하십시오.

<a id="install"></a>

## 다운로드

[릴리스 페이지](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)에서 컴퓨터에 맞는 파일을 선택하세요.

| 파일 | 추천 대상 |
| --- | --- |
| `WOF_NAI_Studio_Windows_3.5.0_Setup.exe` | **대부분의 Windows 사용자에게 추천.** 관리자 권한 없이 사용자 폴더에 설치되며 시작 메뉴와 바탕 화면 바로가기를 만듭니다. |
| `WOF_NAI_Studio_Windows_3.5.0_Portable.zip` | 원하는 폴더나 USB에 담아 여러 PC에서 휴대할 때. 압축 해제 후 `nai_launcher.exe`를 실행합니다. |
| `WOF_NAI_Studio_macOS_3.5.0_Portable.zip` | macOS 13.5 이상 Apple Silicon 및 Intel Mac 공용 유니버설 패키지. |

두 Windows 버전 모두 앱에서 업데이트할 수 있습니다. Mac에서는 압축을 풀어 응용 프로그램으로 옮기고 업데이트할 때는 종료 후 Finder에서 교체합니다. 먼저 [앱 데이터, 별도 갤러리와 원고를 백업](docs/guide/ko/faq.md)하세요.

> **첫 실행**　Windows 설치 프로그램은 아직 서명되지 않았고 Mac 앱은 Apple 공증 전입니다. 경고가 표시되면 다운로드 출처와 릴리스에 포함된 SHA-256 체크섬을 확인하세요.

<a id="new"></a>

## 3.5의 새로운 기능

**사이드바 도우미**　태그를 먼저 찾고 프롬프트를 다듬어 달라고 요청해 보세요. 작업 중에는 최근 단계가 보입니다. 답변 위의 소요 시간을 누르면 검색 결과와 참조 이미지, 중간 답변을 다시 볼 수 있습니다. 위로 스크롤해도 읽던 위치가 유지됩니다.

**프롬프트와 인물 위치**　추가한 문구와 지운 문구를 줄별로 비교하고 수정한 전체 내용을 복사할 수 있습니다. 마지막 개별 수정을 취소한 뒤 초안이 그대로라면 다시 실행할 수 있습니다. 인물 위치도 변경 전후를 전환해 비교할 수 있습니다.

**새로운 시점 네 가지**　‘해수면 아래’에서 방조제와 해수면 아래 680m에 있는 구시가지 옥상을 오가 보세요. ‘온상’에서 꽃부리가 펼쳐지면 몇 초 뒤 같은 파동이 발밑까지 전해집니다. 이제 13개 장면에서 두 가지 시점을 지원합니다.

> **보관할 화풍 탐색 이미지는 업데이트 전에 저장하세요.** 업데이트 후 첫 실행을 포함해 앱을 시작할 때마다 이전 탐색에서 좋아요를 누르지 않은 이미지를 삭제합니다. 좋아요를 누른 이미지, 취향 학습 기록, 갤러리에 별도로 저장한 작품은 유지됩니다.

<a id="stories"></a>

<table>
  <tr>
    <td width="50%"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="스토리 공방" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="내 책장" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/ko/writing.md">스토리 공방</a></b><br>로컬 Markdown 원고를 열어 개요와 설정을 정리합니다. 집필 도우미에게 이어 쓰기를, 자료 담당에게 앞 내용 확인을 맡기고 수정은 장별로 비교해 선택합니다.</td>
    <td valign="top"><b><a href="docs/guide/ko/writing.md">내 책장</a></b><br>선택한 책만 서재에 올려 원고를 수정하는 동안에도 이전 판을 읽습니다. 독서 위치와 책갈피를 기억하고 종이 여섯 종류를 지원합니다. 원고는 TXT나 EPUB으로 내보낼 수 있습니다.</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="게임 공방" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/game-play.png"><img src="docs/images/studio/game-play.png" alt="게임 라이브러리" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b><a href="docs/guide/ko/games.md">게임 공방</a></b><br>스토리 그래프에서 장면과 선택지, 결말을 잇고 조건과 결과를 설정합니다. 필요한 배경이나 캐릭터 그림은 미술 요청을 보내 캔버스나 갤러리에서 골라 전달합니다.</td>
    <td valign="top"><b><a href="docs/guide/ko/games.md">게임 라이브러리</a></b><br>캐릭터 카드를 가져오거나 도입부를 쓰고 NovelAI 또는 Pi에 진행을 맡깁니다. 표정과 배경음, 효과음이 이야기를 따라 바뀝니다. 예전 저장 지점에서 다른 선택을 해도 첫 결말이 남습니다.</td>
  </tr>
</table>

<sub>화면의 잔액, 프롬프트와 대화는 예시입니다. 일부 이미지는 이전 버전의 화면입니다.</sub>

**테스트와 공유**　별도 사본으로 테스트하고 미리 쓴 분기는 오프라인에서도 플레이할 수 있습니다. 게임 패키지는 플레이어에게 보내고 프로젝트는 편집용으로 남깁니다. Windows에서는 [wof-game/1 프로젝트](tool/game_workshop/README.md)를 가져오거나 내보낼 수 있습니다. 신뢰하는 프로젝트만 여세요.

[집필과 독서](docs/guide/ko/writing.md) · [게임 제작과 테스트](docs/guide/ko/games.md) · [전체 변경 기록](CHANGELOG.md#350---2027-01-01)

<a id="start"></a>

## 이미지 생성 3단계

1. **로그인**　본인의 NovelAI 계정, API 토큰 또는 호환 서비스를 사용합니다. 게스트로 로컬 그림과 태그를 둘러볼 수도 있습니다.
2. **생성**　왼쪽에서 모델을 고르고 프롬프트를 씁니다. 예상 비용을 확인하고 생성 버튼이나 `Ctrl+Enter`를 누르면 가운데 무한 캔버스에 묶음별로 나타납니다.
3. **이어 그리기**　작가 조합과 캐릭터 설정을 블록으로 저장합니다. 갤러리에서 생성 정보가 있는 원본을 열어 설정을 다시 불러오면 그 그림에서 이어 그릴 수 있습니다.

자세한 안내는 [빠른 시작](docs/guide/ko/quick-start.md)을 참고하세요.

<a id="ideas"></a>

## 주요 기능

[블록](#mixes) · [화풍 탐색](#styles) · [작가 검색](#codex) · [도우미](#assistant) · [갤러리](#archive) · [편집](#editing)

<a id="images"></a>

### 텍스트로 그리기와 여러 인물 배치

**장면 묘사하기**　몇 글자만 입력해도 [태그와 예시](docs/guide/ko/tags-wiki.md)를 찾고 프롬프트 옆에 [번역](docs/guide/ko/translation.md)을 표시할 수 있습니다. 비 오는 정류장에서는 [인물별로 외모와 동작, 위치를 지정해](docs/guide/ko/generation.md) 왼쪽 사람은 우산을 들고 오른쪽 사람은 비를 피해 달려오게 합니다.

**모델과 비용**　V5, V4.5 등을 지원합니다. 크기, 장수, 스텝에 따라 예상 비용을 갱신합니다. V5 배터리가 부족하면 알리고 Anlas 전환 전에 확인을 받습니다. 실제 요금은 서비스에서 정산합니다.

### 무한 캔버스, 접는 사이드바와 움직이는 배경 27종

<img src="docs/images/readme/en/channel-themes.webp" alt="27종 캔버스 배경 테마 모음" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/hero-collapsed.webp" alt="좌우 접이식 패널과 프로스트 도크"></td>
    <td width="50%"><img src="docs/images/readme/en/channel.webp" alt="캔버스 표시 설정"></td>
  </tr>
  <tr>
    <td>
      <b>사이드바 접기</b><br>양쪽 패널을 가장자리로 끌어 캔버스를 넓히세요. 왼쪽에서 모델 선택, 시드 고정과 생성을 하고 오른쪽에서 최근 그림 4장을 확인합니다.
    </td>
    <td>
      <b>움직이는 배경 27종</b><br>실시간 장면 22종과 문자 아트 5종 중 고르거나 시작할 때마다 무작위로 바꿀 수 있습니다. 패널 투명도도 조절할 수 있습니다.
    </td>
  </tr>
</table>

**나란히 비교하기**　[무한 캔버스](docs/guide/ko/canvas.md)에 마음에 드는 한 장을 고정하고 새 그림을 옆에 둡니다. 축소하면 전체 배색을, 확대하면 눈빛과 머리카락을 비교할 수 있습니다.

생성 결과는 무한 팬/줌 캔버스에 배치별로 정리됩니다(스크롤 이동, `Ctrl+스크롤` 확대/축소, WASD 탐색, Space 길게 눌러 인페인트 원본 비교). → [캔버스 가이드](docs/guide/ko/canvas.md)

<a id="mixes"></a>

### 프롬프트 블록 · 한 번 써 두고 여러 번 사용하기

<img src="docs/images/readme/en/blocks-library.webp" alt="블록 라이브러리" width="100%">

작가, 의상, 캐릭터 설정과 자주 쓰는 문구를 따로 저장합니다. 3.0에서는 추첨 설정을 유지한 채 블록 전체를 넣거나 글만 넣어 몇 단어를 바꿀 수 있습니다.

- **고정**　머리 모양과 눈 색, 작은 머리핀을 매번 넣습니다.
- **순서**　요청마다 의상을 하나씩 바꿉니다. 한 번에 여러 장을 그리면 같은 옷이 어떻게 다르게 표현되는지 비교할 수 있습니다.
- **무작위**　개수와 출현 확률로 배경, 날씨나 소품을 뽑습니다. 마음에 든 거리는 잠그고 날씨만 바꿀 수 있습니다.

**화풍도 통째로 저장합니다.** 부정 프롬프트, 생성 설정과 여러 미리보기를 담을 수 있습니다. 긴 문구는 임시 블록으로 나눠 수정하거나 비교한 뒤 따로 저장합니다.

**이렇게도 써 보세요**

- **한 사람에게 여러 벌을, 같은 옷을 여러 사람에게.** 한 소녀에게 야구 점퍼와 드레스, 헐렁한 우비를 입히면 의상 설정집 한 쪽이 완성됩니다. 반대로 내 캐릭터들에게 똑같은 앞치마를 입혀 나란히 놓으면 카페 벽에 걸린 직원 소개 사진 같아집니다.
- **여행 사진 속 깜짝 손님.** 아침엔 꽃시장, 오후엔 바닷가, 밤엔 기차를 타는 일정입니다. 날씨는 그때그때 달라지고 가끔 치즈 고양이가 사진에 찍힙니다. 그 고양이가 소녀를 따라 막차에 올라탄다면 다음 장면이 궁금해지겠죠.
- **이야기의 첫 장면을 뽑기로.** 직업과 장소, 행동을 하나씩 뽑았더니 ‘기사’, ‘한밤중 편의점’, ‘어묵 고르기’가 나왔습니다. 철제 장갑을 낀 채 집게로 어묵을 집으려는 모습이 벌써 눈에 그려집니다.

→ [프롬프트 블록](docs/guide/ko/blocks.md)

<a id="styles"></a>

### 화풍 탐색

마음에 드는 작가 조합으로 시리즈를 그리거나 같은 캐릭터가 여러 화풍에서 어떻게 보이는지 비교할 수 있습니다.

- 취향 보관함을 선택하고 작가 블록과 필요한 화풍 태그를 추가하세요. 이미지 설정에서 정한 장면을 여러 보관함에서 함께 사용할 수 있습니다.
- 자동으로 시작하세요. 새로운 조합을 더 보려면 탐색으로, 마음에 드는 방향으로 세밀하게 조정하려면 집중으로 전환하세요.
- 예상 비용을 확인한 뒤 Enter를 눌러 한 장을 생성하세요. 마음에 들면 L을 누르고, 그렇지 않으면 싫어요를 선택하세요. 건너뛰어도 싫어요로 기록되지 않습니다.
- 스페이스바를 누르고 있으면 마지막으로 좋아요를 누른 이미지와 비교할 수 있습니다. R로 레시피를 보고 S로 로컬 갤러리에 저장하세요.

**이렇게도 써 보세요**

- **같은 바닷가, 세 가지 분위기.** 해변에 앉은 소녀를 은은한 수채화로 그리면 여행 일기 한 쪽처럼 보입니다. 굵은 선과 선명한 색을 쓰면 여름 탄산음료 광고가 되고, 짙은 파랑과 보라를 두껍게 칠하면 음반 표지 같은 느낌이 납니다.

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="연녹색 유적과 작은 인물" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="남색 물가와 흰옷" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="분홍 배경과 원근" width="100%"></a></td>
  </tr>
</table>

<p align="center"><sub>Studio에 포함된 화풍 예시</sub></p>

→ [화풍 탐색과 선발](docs/guide/ko/style-explore.md)

<a id="codex"></a>

### 코덱스 도감과 Tag 릴레이

<img src="docs/images/readme/en/online-codex.webp" alt="온라인 갤러리 · 코덱스 도감" width="100%">

온라인 갤러리의 **코덱스 도감**에서 커뮤니티가 모은 작가별 예시, 화풍 조합, 조명과 구도를 봅니다. 한 작가의 선과 다른 작가의 색감이 좋다면 두 태그를 섞어 비중을 조절합니다.

- **작가 상세 보기**　모델별 예시, 자주 쓰는 가중치와 V5 재현도 평가를 확인하고 비슷한 작가나 이 작가가 포함된 조합을 찾습니다.
- **Tag 릴레이**　작가와 태그를 모아 가중치와 순서를 조절하고 중복을 없앱니다. NAI와 SD 형식을 전환해 프롬프트를 바꾸거나 덧붙이고 블록으로 저장할 수 있습니다.

→ [코덱스 도감과 온라인 갤러리](docs/guide/ko/codex.md)

### 경량 번역, 태그 확장 & 태그 백과

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/translation.webp" alt="프롬프트 이중 언어 번역"></td>
    <td width="50%"><img src="docs/images/readme/en/tag-expansion.webp" alt="태그 확장"></td>
  </tr>
  <tr>
    <td>
      <b>프롬프트 번역</b><br>경량 번역은 기본으로 켜져 있습니다. 태그와 정확히 일치하는 로컬 번역을 아래에 표시하며 번역 아이콘으로 켜고 끌 수 있습니다. 번역 블록은 모델 번역과 양방향 편집을 지원합니다. → <a href="docs/guide/ko/translation.md">안내</a>
    </td>
    <td>
      <b>자동 완성과 관련 태그</b><br>입력하면서 뜻과 철자 제안을 확인합니다. <code>Ctrl+클릭</code>으로 검색하고 <code>Ctrl+드래그</code>로 자주 함께 쓰는 태그를 찾습니다. Mac에서는 <code>⌘</code>를 사용하세요. → <a href="docs/guide/ko/tags-wiki.md">안내</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/en/wiki.webp" alt="태그 백과" width="100%">

**태그 백과**　비슷한 태그가 어떻게 다른지 궁금할 때 내장 Danbooru Wiki에서 오프라인으로 뜻과 자주 쓰는 조합을 확인하세요. 필요할 때 예시를 불러오고 적절한 태그를 블록에 추가할 수 있습니다.

### 로컬 의미 검색(RAG)과 유사 이미지 검색

<img src="docs/images/readme/en/settings-rag.webp" alt="시맨틱 검색 설정" width="100%">

선택 구성요소인 EmbeddingGemma 2가 태그, 백과, 블록, 갤러리의 색인을 로컬에 만듭니다. ‘비 내린 뒤 거리’라는 말로 영어 태그, 저장한 블록과 예전 그림을 찾을 수 있습니다. 도우미도 색인이 있는 자료를 함께 검색합니다.

**예전 그림 찾기**　파일 이름이 기억나지 않아도 ‘밤에 불이 켜진 편의점’이라는 설명이나 채팅에 남은 썸네일로 [비슷한 그림을 검색](docs/guide/ko/rag.md)합니다. 원본에 생성 정보가 남아 있다면 [설정을 다시 불러와](docs/guide/ko/gallery.md) 이어서 그릴 수 있습니다.

<a id="assistant"></a>

### NAI Agent 이미지 도우미

<table>
  <tr>
    <td width="50%"><img src="docs/images/studio/agent-ko-tools.png" alt="태그를 찾는 사이드바" width="100%"></td>
    <td width="50%"><img src="docs/images/studio/agent-ko-reply.png" alt="최종 답변과 소요 시간" width="100%"></td>
  </tr>
</table>

<sub>3.5 사이드바에 같은 예시 대화를 표시했습니다. 왼쪽은 태그 검색 중이고 오른쪽은 답변이 끝난 모습입니다.</sub>

이미지 생성과 화풍 탐색에서 **NAI Agent**를 열 수 있습니다. 내장 Pi 1.12.0에 모델을 연결해 프롬프트 수정, 태그 검색, 블록 나누기, 갤러리 정리와 참조 준비를 맡깁니다.

- **작업 과정 보기**　CodeMode는 호출 예정인 도구와 실제 실행 결과를 구분합니다. 소요 시간을 누르면 해당 대화의 작업 기록이 펼쳐지고 각 도구를 누르면 세부 정보를 볼 수 있습니다.
- **변경 확인**　차이 카드로 바뀐 문구를, 위치 카드로 인물 배치를 봅니다. 갤러리 일괄 정리 전 대상 이미지도 확인합니다.
- **권한과 비용**　읽기 전용, 질문, 자동, 전체 권한을 지원합니다. 도우미가 생성이나 클라우드 이미지 처리를 요청할 때는 예상 비용이 0이어도 매번 가격 카드로 확인합니다.
- **프롬프트 세트**　의상, 표정, 콘티를 여러 안으로 받아 항목별 문구, 인물 위치와 설정을 조절합니다. 가져오기는 문구를 불러오고 개별 생성은 해당 그림 한 장을 요청합니다.
- **긴 대화와 확장 기능**　긴 대화에서 과거 메시지로 바로 이동할 수 있습니다. Skill, MCP 서버와 CodeMode를 지원합니다.

**다음 장면 구상하기**　역으로 뛰어 들어가는 소녀와 막차에 탄 소녀를 그렸다면 그사이에 얼마나 급했는지 보여 주는 장면을 [NAI Agent](docs/guide/ko/nai-agent.md)에게 부탁해 프롬프트로 받아 보세요. 벤치에 두고 온 우산에서 물이 뚝뚝 떨어지는 그림 한 장이면 충분할지도 모릅니다.

**소설과 게임 만들기**　그 우산을 주운 사람은 누구일까요? [스토리 공방](docs/guide/ko/writing.md)에서 이어 쓰고 내 책장에서 읽을 수 있습니다. [게임 공방](docs/guide/ko/games.md)에 역 배경과 캐릭터를 넣고 대사와 소리를 붙여 주인을 찾을지 분실물 센터에 맡길지 플레이어가 고르게 할 수도 있습니다.

<sub>AI 도우미는 별도 모델 서비스에 연결하며 비용은 해당 서비스에 따릅니다.</sub>

→ [NAI Agent 가이드](docs/guide/ko/nai-agent.md)

<a id="archive"></a>

### 로컬 갤러리 & 온라인 갤러리

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/gallery.webp" alt="로컬 갤러리"></td>
    <td width="50%"><img src="docs/images/readme/en/online.webp" alt="온라인 갤러리"></td>
  </tr>
</table>

- **로컬 갤러리**　날짜, 파일명, 인물, 프롬프트로 찾고 격자, 폭포형, 같은 높이의 행으로 봅니다. 중첩 컬렉션, 두 장 비교, 슬라이드 쇼, 삭제 풀 복구를 지원합니다. 탐색할 폴더와 새 그림 저장 위치는 따로 관리합니다.
- **시간 눈금과 설정 재사용**　오른쪽 눈금을 연월에서 특정 시각까지 확대해 미리 보고 이동합니다. 원본에서 모델, 프롬프트, 시드를 불러오며 정보가 빠졌다면 재사용할 수 없는 이유를 보여 줍니다.
- **온라인 갤러리** 네이티브 **코덱스 도감** 외에도 **AI TAG, Danbooru, Safebooru, Gelbooru**를 지원하며 다중 이미지 페이지별 메타데이터, 랭킹, 즐겨찾기 작가, 블랙리스트, 생성 페이지 전송을 제공합니다.

→ [갤러리 가이드](docs/guide/ko/gallery.md)

<a id="editing"></a>

### 참조 이미지, 디렉터 도구, 인페인트 & 업스케일

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/tools-inpaint.webp" alt="인페인트 편집기"></td>
    <td width="50%"><img src="docs/images/readme/en/tools-upscale.webp" alt="업스케일"></td>
  </tr>
</table>

**좋은 부분 남기기**　[참조 이미지](docs/guide/ko/references.md)로 캐릭터의 인상을 유지하거나 손만 다시 그릴 수 있습니다. 세로 그림의 [양옆을 채워 배경화면을 만들거나 배경을 지워 게임 캐릭터로 쓸 수 있습니다](docs/guide/ko/image-tools.md).

- **이미지 기반 생성과 참조**　스케치로 구도를 잡습니다. V4와 V4.5는 Vibe로 색과 붓질을, V4.5와 V5는 정밀 참조로 인물과 화풍을 참고합니다. V5는 의상과 인물을 따로 지정할 수 있습니다.
- **디렉터 도구** 배경 제거, 잡선 정리, 선화 추출, 스케치, 채색, 표정 보정 및 로컬 픽셀 정렬.
- **인페인트 편집기** 브러시, 스마트 마술봉, 선택 영역, 복제 도장, 레이어를 갖춘 전체 화면 편집기에서 바로 “적용 후 생성”.
- **확대**　NovelAI 클라우드 2배 확대와 로컬 Real-ESRGAN을 지원합니다. 호환 Windows 기기에서는 RTX Video와 SeedVR2도 선택할 수 있습니다. 로컬 처리는 Anlas를 쓰지 않습니다.

함께 쓰면 정밀 참조가 Vibe보다 우선합니다. V5 인페인팅 중에는 정밀 참조가 일시 중지됩니다.

→ [이미지 기반 생성, Vibe와 정밀 참조](docs/guide/ko/references.md) · [이미지 도구 가이드](docs/guide/ko/image-tools.md)

<a id="desktop"></a>

### 그 밖의 기능

- **모델 선택**　V1부터 V4.5와 V5까지 지원합니다. 배경과 각 캐릭터의 프롬프트를 따로 쓰고 위치를 지정합니다. 지원 모델에서는 배경이 투명한 캐릭터 일러스트도 만들 수 있습니다.
- **생성 초안 백업**　기본 설정으로 최근 7일간의 백업을 최신순으로 최대 50개까지 보관합니다. 저장 공간 설정에서 용량을 확인하고 정리할 수 있습니다.
- **독립 리소스 창** 로컬 갤러리, 블록, Vibe, 정밀 참조를 별도 창으로 띄워 항상 위 고정·원클릭 호출·작업 공간 드래그 지원.
- **창작 통계**　달력에서 그날의 그림을 다시 보고 자주 쓴 작가, 모델, Anlas 사용량을 확인하세요. 집필과 모험은 따로 집계됩니다. 일별 추이를 보고 CSV로 내보내거나 한 해의 기록을 장서표로 만들 수 있습니다.
- **외부 도우미와 Krita**　설정의 브리지 및 연동 화면에서 인계 안내를 복사하세요. 외부 도우미에게 프로젝트 하나만 맡기거나 여러 작업 공간에서 자료를 찾고 이미지 초안을 준비하도록 할 수 있습니다. 생성은 Studio에서 직접 시작합니다. Krita 연동은 따로 켤 수 있습니다.
- **데스크톱 완성도** 80%–150% 통합 UI 배율, Windows 로그인 시 자동 실행 및 구버전 폴더 마이그레이션, `F1` 단축키 커스터마이징, 5개 언어 UI 및 라이트/다크 테마.

## 개인정보 및 네트워크

- **내 컴퓨터에서 처리**　로컬 갤러리 열람과 정리, 의미 검색 색인 생성, 로컬 확대는 내 기기에서 처리합니다. 일부 도구는 처음 쓸 때 모델이나 실행 환경을 내려받습니다.
- **서비스에 보내는 내용**　온라인 생성 시 프롬프트, 설정, 활성화한 참조 이미지를 선택한 서비스에 보냅니다. 원격 번역이나 도우미를 사용하면 관련 텍스트와 대화, 첨부 이미지가 설정한 모델 제공업체로 전송됩니다. 비용은 해당 업체에서 별도로 청구합니다.
- **기타 네트워크 기능**　온라인 갤러리, 도감, 업데이트 확인, 선택 구성 요소 다운로드에는 인터넷 연결이 필요합니다.
- 자동 번역은 기본 꺼짐이며, 선택형 Danbooru 온라인 연관 태그는 해당 태그만 전송하고 전체 프롬프트는 전송하지 않습니다.

자세한 내용은 [FAQ](docs/guide/ko/faq.md)를 참고하세요.

<a id="guide"></a>

## 가이드 목록

**[가이드 16편 모두 보기](docs/guide/ko/README.md)**

| 가이드 | 내용 |
| --- | --- |
| [설치와 첫 생성](docs/guide/ko/quick-start.md) | 패키지 선택, 로그인, 비용 확인과 원본 재사용 |
| [생성 설정과 다인 구도](docs/guide/ko/generation.md) | 배경과 인물 프롬프트 분리, 위치·크기·스텝·시드 비교 |
| [무한 캔버스와 기록](docs/guide/ko/canvas.md) | 배치 비교, 기준 이미지 고정, 패널 접기와 수정 전후 확인 |
| [자동 완성과 태그 백과](docs/guide/ko/tags-wiki.md) | 별칭, 연관 태그와 예시 이미지 찾기 |
| [프롬프트 번역](docs/guide/ko/translation.md) | 로컬 태그 번역과 번역 블록 |
| [프롬프트 블록](docs/guide/ko/blocks.md) | 인물 고정, 순서대로 옷 바꾸기, 무작위 배경과 화풍 저장 |
| [코덱스 도감과 온라인 갤러리](docs/guide/ko/codex.md) | 작가 예시 비교, 가중치 조절과 생성 편집기로 보내기 |
| [화풍 탐색](docs/guide/ko/style-explore.md) | 화풍 비교, 취향에 맞는 조정과 이미지 저장 |
| [이미지 기반 생성, Vibe와 정밀 참조](docs/guide/ko/references.md) | 밑그림, 스타일, 인물, 의상 중 필요한 참조와 적용 상태 확인 |
| [부분 다시 그리기, 감독 도구와 확대](docs/guide/ko/image-tools.md) | 마스크, 화면 확장, 선화 추출, 업스케일 방식 선택 |
| [로컬 갤러리와 설정 재사용](docs/guide/ko/gallery.md) | 폴더 추가, 날짜·태그 검색과 생성 정보 불러오기 |
| [로컬 의미 검색과 유사 이미지 찾기](docs/guide/ko/rag.md) | 실행 환경 구성, 필요한 색인 생성과 설명·이미지로 검색 |
| [이미지 도우미 NAI Agent](docs/guide/ko/nai-agent.md) | 권한 설정, 변경 사항 검토와 여러 시안 비교 |
| [글쓰기와 개인 서재](docs/guide/ko/writing.md) | 마크다운 원고 열기, 수정 검토, 서재 등록과 내보내기 |
| [게임 라이브러리와 제작](docs/guide/ko/games.md) | 역할극 시작과 내 그림을 활용한 분기 장면 만들기 |
| [비용, 백업과 문제 해결](docs/guide/ko/faq.md) | 업데이트, 데이터 이전, 사용량 확인과 로그인 문제 해결 |

<details>
<summary><b>소스에서 빌드</b></summary>

Windows는 Windows 10/11 x64, Flutter 3.47.7(`tool/flutter-sdk.json` 참조), Visual Studio 2022 “C++를 사용한 데스크톱 개발”, Git LFS, NuGet CLI가 필요합니다. macOS 유니버설 빌드는 [DEVELOPMENT.md](DEVELOPMENT.md#macos-通用包)를 참고하세요.

```bash
git clone https://github.com/z15087716457-stack/W.O.F_NAI_Launcher.git
cd W.O.F_NAI_Launcher
git lfs install && git lfs pull
flutter pub get
dart run tool/generate.dart
flutter gen-l10n
flutter build windows --release --no-tree-shake-icons
```

패키징은 Windows `scripts/package_windows_release.ps1`, macOS `scripts/build_macos.sh --release` 및 `scripts/package_macos_release.sh`를 사용합니다. 개발 규칙은 [DEVELOPMENT.md](DEVELOPMENT.md), 변경 기록은 [CHANGELOG.md](CHANGELOG.md)를 참고하세요.

</details>

## 감사의 글 및 라이선스

- 본 프로젝트는 [Aaalice233/Aaalice_NAI_Launcher](https://github.com/Aaalice233/Aaalice_NAI_Launcher)(MIT)에서 포크되었습니다. 원작자의 오픈소스 기여에 감사드립니다. 이 포크는 업스트림과 무관하며, 문제는 본 저장소의 Issues에 제보해 주세요.
- macOS 지원, 갤러리 및 생성 개선 PR과 검증을 제공해 준 기여자 [Miint-Sunny](https://github.com/Miint-Sunny) 님께 감사드립니다.
- 화풍 유전 알고리즘 아이디어는 [monineko/PromptCard-Studio](https://github.com/monineko/PromptCard-Studio)(GPL-3.0)를 참고한 독립 Dart 구현이며 소스 코드를 복사하지 않았습니다.
- 네이티브 코덱스 도감은 커뮤니티에서 관리하는 QuickTagCloud 법전 데이터를 활용합니다. 모든 정리자분들께 감사드립니다.
- NAI Agent는 [Pi](https://github.com/earendil-works/pi)(MIT)를 기반으로 합니다.
- 본 프로젝트는 [MIT License](LICENSE)로 공개됩니다. 동봉된 데이터·글꼴·구성 요소의 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 확인하세요.
