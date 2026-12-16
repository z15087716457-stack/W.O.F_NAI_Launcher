<p align="center"><img src="assets/images/wof_logo_full.png" alt="W.O.F NAI Studio" width="210"></p>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en-US.md">English</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong></p>

<h1 align="center">NovelAI 이미지 생성 런처</h1>

<p align="center"><a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><b>3.0 다운로드</b></a>　·　<a href="docs/guide/ko/README.md"><b>튜토리얼 목차</b></a>　·　<a href="docs/guide/ko/quick-start.md"><b>첫 이미지</b></a>　·　<a href="CHANGELOG.md#300---2026-12-16"><b>변경 내역</b></a>　·　<a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues"><b>문제 신고</b></a></p>

**W.O.F NAI Studio**는 Windows와 macOS에서 NovelAI로 그림을 그리는 비공식 앱입니다. 한 문장으로 시작하거나 예전 작품에서 마음에 든 화풍을 불러와 같은 캐릭터에게 새 옷을 입히고 다른 장소에서 그릴 수 있습니다.

온라인 생성에는 본인의 NovelAI 계정이나 호환 서비스가 필요합니다. 로그인 전에도 컴퓨터에 있는 그림을 정리하고 태그를 찾고 자주 쓰는 프롬프트를 저장할 수 있습니다.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/en/hero-dark.webp">
  <img src="docs/images/readme/en/hero.webp" alt="이미지 생성과 무한 캔버스" width="100%">
</picture>

<p align="center"><sub>왼쪽에서 모델·프롬프트·인물을 설정하고, 가운데에서 결과를 비교하고, 오른쪽에서 기록을 확인합니다.</sub></p>

<a id="ideas"></a>

## Studio로 무엇을 그릴 수 있나요?

| 하고 싶은 일 | 이렇게 쓸 수 있어요 |
| --- | --- |
| **[상상한 장면 그리기](#images)** | 비 오는 밤에 버스를 기다리는 두 사람에게 빨간 외투와 파란 우산을 각각 주고 위치와 동작을 따로 정합니다. |
| **[좋아하는 화풍 찾기](#styles)** | 같은 캐릭터를 경쾌한 만화 선, 부드러운 수채화, 두꺼운 붓 터치로 그려 볼 수 있습니다. |
| **[캐릭터 시리즈 만들기](#mixes)** | 외모를 저장하고 평상복, 정장, 우비를 차례로 입혀 의상 설정집을 만듭니다. |
| **[마음에 든 그림 다듬기](#editing)** | 손만 고치거나 세로 그림 양옆을 채워 배경화면을 만들고 배경을 지워 게임용 캐릭터로 쓸 수 있습니다. |
| **[예전 그림 이어 그리기](#archive)** | ‘밤에 불 켜진 편의점’처럼 기억나는 장면으로 검색하고 원본에 생성 정보가 남아 있다면 설정을 다시 불러옵니다. |
| **[AI와 다음 장면 구상하기](#assistant)** | 두 그림을 도우미에게 보여 주고 그사이 무슨 일이 있었을지 물어 다음 장면의 프롬프트를 받아 봅니다. |
| **[삽화로 이야기 만들기](#stories)** | 캐릭터를 주인공으로 소설을 쓰거나 가지고 있는 배경과 캐릭터로 친구가 결말을 고르는 게임을 만듭니다. |

<a id="images"></a>

## 상상한 장면 그리기

원하는 장면을 글로 적습니다. 비 온 뒤 길에 가로등이 비치게 하려면 반사와 관련된 영어 태그와 뜻, 예시를 찾아보세요. 긴 프롬프트에도 번역을 나란히 표시해 밤을 아침으로 바꿀 때 고칠 단어를 쉽게 찾을 수 있습니다.

두 사람을 함께 그릴 때 정류장과 날씨는 한 번만 적고 외모와 옷, 동작, 위치는 따로 정합니다. 왼쪽에는 빨간 외투를 입은 사람, 오른쪽에는 파란 우산을 든 사람을 두고 한 명이 돌아보게 하면 재회 장면이 됩니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tag-expansion.webp"><img src="docs/images/readme/en/tag-expansion.webp" alt="태그 검색, 관련 단어와 예시" width="100%"></a><br><sub>태그 검색, 관련 단어와 예시</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/translation.webp"><img src="docs/images/readme/en/translation.webp" alt="프롬프트 번역" width="100%"></a><br><sub>프롬프트 번역</sub></td>
  </tr>
</table>

<details>
<summary>태그 검색과 번역, 두 인물의 색이 섞일 때</summary>

### ‘축축한 느낌’을 눈에 보이는 요소로 바꾸기

‘비 온 뒤 승강장 불빛이 발끝까지 닿는다’는 세 장면이 될 수 있습니다. 고인 물에 비친 불빛, 안개에 번지는 빛무리, 렌즈에 맺힌 물방울 너머 흐려진 전조등입니다. 세 가지를 따로 남기면 무엇이 다른지 비교할 수 있습니다.

~~~text
rain, puddle, reflection, wet pavement
mist, backlighting, light rays
water droplets, out of focus, bokeh
~~~

Ctrl(Mac은 ⌘)을 누르고 클릭해 별칭과 뜻을 확인하고 구간을 선택해 함께 쓰는 태그를 봅니다. 미니 백과의 예와 반례에서 렌즈의 빗방울과 젖은 머리카락을 구분합니다. 연관어를 Shift 클릭해 블록에 모으고 색인을 만든 뒤 설명으로 검색할 수도 있습니다.

**맑은 날에도 넣어 보세요.** 비를 빼고 반사를 두면 썰물 때의 해변이나 물을 뿌린 거리가 나올 수 있습니다. 밤을 빼고 역광과 안개만 두면 아침 역처럼 보이기도 합니다. 이렇게 만든 블록은 여름 수영장에도 쓸 수 있습니다.

### 두 사람의 색이 뒤섞일 때

오른쪽 인물을 끕니다. 왼쪽이 계속 파란 우산을 들면 공통 프롬프트와 고정 블록을 확인합니다. 둘일 때만 섞이면 위치를 벌리고 물건과 색을 같은 인물 칸에 씁니다. 물체도 배치할 수 있습니다. 왼쪽에 빛나는 자판기, 오른쪽에 승객 한 명을 놓아 보세요.

긴 프롬프트는 영문 아래 번역을 붙이고 바뀐 구절만 다시 번역합니다. V5의 긴 문장이나 구역도 원문과 대조합니다. 표현 전체를 바꾸고 싶으면 번역 블록에서 영문 결과를 확인한 뒤 적용합니다.

</details>

[생성 설정과 다인 구도](docs/guide/ko/generation.md) · [자동 완성과 태그 백과](docs/guide/ko/tags-wiki.md) · [프롬프트 번역](docs/guide/ko/translation.md)

<a id="styles"></a>

## 좋아하는 화풍 찾기

법전 도감에서 작가별 예시를 둘러보세요. 한 작가의 선과 다른 작가의 색감이 마음에 든다면 두 작가 태그를 한 프롬프트에 넣어 어떤 느낌이 나는지 볼 수 있습니다.

<table>
  <tr>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c01.jpg"><img src="assets/images/explore-example-c01.jpg" alt="연녹색 유적과 작은 인물" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c04.jpg"><img src="assets/images/explore-example-c04.jpg" alt="남색 물가와 흰옷" width="100%"></a></td>
    <td width="33%" valign="top"><a href="assets/images/explore-example-c12.jpg"><img src="assets/images/explore-example-c12.jpg" alt="분홍 배경과 원근" width="100%"></a></td>
  </tr>
</table>

<sub>위 세 장은 프로젝트에 포함된 화풍 예시입니다. 누르면 크게 볼 수 있습니다.</sub>

작가 이름을 잘 몰라도 화풍 탐색에서 마음에 드는 그림을 고르면 그 그림에 쓰인 작가 태그로 새 조합을 찾을 수 있습니다. 예시와 프롬프트, 설정을 함께 저장해 두면 다음 캐릭터도 그림을 보며 화풍을 고를 수 있습니다.

<details>
<summary>작가 찾기, 화풍 조합과 저장</summary>

**작가 20명 중 3명만 골라도 순서를 제외하고 1,140가지입니다.** 순서, 가중치, 연도, 재료와 빛은 아직 넣지도 않았습니다. 전부 그릴 필요 없이 우연히 만난 한 장에서 시작해 범위를 좁힐 수 있습니다.

### 예시 한 장에서 의외의 작가 조합 찾기

연필처럼 느슨한 선과 깔끔한 단색 면을 원한다면 선과 색을 따로 찾습니다. 법전 도감에서 개인 작가, 화풍 조합, 빛과 구도 모음을 보고 같은 작가의 V4.5와 V5 예시를 비교합니다. 자주 쓰이는 가중치의 중앙값과 V5 재현 평가로 먼저 시험할 후보를 고릅니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online-codex.webp"><img src="docs/images/readme/en/online-codex.webp" alt="법전 도감과 태그 중계 도크" width="100%"></a><br><sub>법전 도감과 태그 중계 도크</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/online.webp"><img src="docs/images/readme/en/online.webp" alt="온라인 출처와 결과" width="100%"></a><br><sub>온라인 출처와 결과</sub></td>
  </tr>
</table>

유사 작가에서는 대체 후보를, 해당 작가가 들어간 조합에서는 서로 보완할 후보를 찾습니다. 두 묶음을 태그 중계 도크에 넣어 긍정과 부정을 나누고 중복, 순서, 가중치를 조절합니다. 여러 안을 저장해 전환하거나 NAI, SD, 일반 태그로 복사할 수 있습니다.

### 화풍을 교차하고 남길 특징 고르기

작가 A가 그린 머리카락이 좋다면 A는 고정하고 다른 작가만 무작위로 바꿔 배경과 색감 차이를 볼 수 있습니다. 마음에 드는 그림을 골라 그 조합으로 이어 그립니다.

<a href="docs/images/readme/en/explore-evolution.webp"><img src="docs/images/readme/en/explore-evolution.webp" alt="후보, 세대와 작가 가중치" width="100%"></a>

- **발산**　교차와 새 작가 유입, 가중치 변화를 넓게 줍니다. 썸네일로 색면과 윤곽을 먼저 봅니다. 손 하나가 어색하다고 흥미로운 화풍까지 버릴 필요는 없습니다.

- **균형**　선택한 그림에 자주 등장한 작가를 봅니다. A를 잠그고 다른 한 명을 제외해 보세요. 배경이 갑자기 비면 다시 확인할 단서입니다.

- **수렴**　작가는 추가하거나 빼지 않고 가중치만 조절합니다. 두 장을 확대해 눈의 하이라이트, 머리카락 가장자리와 그림자 경계를 봅니다.

**이전 세대를 돌아보는 재미도 있습니다.** 4세대의 인물이 좋고 2세대 하늘이 더 시원하다면 둘을 다시 골라 새 계보를 시험합니다. 모델에는 다시 조합한 프롬프트가 전달됩니다. 어떤 장점이 남았는지는 결과를 보고 판단합니다.

마지막에 시드와 인물을 바꾸고 밤거리를 한낮으로 바꿔 봅니다. 한 장에서만 좋은 결과는 시드와 함께 보관하고 주제를 바꿔도 느낌이 남는 조합은 화풍 라이브러리에 넣습니다. 아이디어마다 데이터셋을 모아 LoRA를 학습할 필요 없이 태그와 가중치를 바꿔 볼 수 있습니다.

</details>

[법전 도감과 온라인 갤러리](docs/guide/ko/codex.md) · [화풍 탐색과 선발](docs/guide/ko/style-explore.md)

<a id="mixes"></a>

## 캐릭터 시리즈 만들기

같은 캐릭터를 자주 그리다 보면 머리핀이나 눈동자 색을 빠뜨리기 쉽습니다. 자주 쓰는 설명을 ‘블록’으로 묶어 저장하면 한 번에 다시 넣을 수 있습니다.

여행 엽서 네 장을 만든다면 단발과 빨간 목도리는 남기고 새벽 부두, 오후 꽃시장, 해 질 녘 산길, 밤의 여관으로 배경을 바꿉니다. 날씨만 무작위로 고르면 뜻밖에 눈이 내린 꽃시장이 가장 마음에 드는 그림이 될지도 모릅니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-library.webp"><img src="docs/images/readme/en/blocks-library.webp" alt="미리보기가 있는 블록 보관함" width="100%"></a><br><sub>미리보기가 있는 블록 보관함</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-dock.webp"><img src="docs/images/readme/en/blocks-dock.webp" alt="블록 사이드바" width="100%"></a><br><sub>블록 사이드바</sub></td>
  </tr>
</table>

<details>
<summary>의상과 날씨 바꾸기, 화풍 저장</summary>

**같은 인물에게 옷 세 벌 입혀 보기.** 외모는 고정 블록에 넣고 비옷, 스웨터, 교복은 순서 블록에 넣습니다. 요청마다 의상이 바뀝니다. 화풍을 비교할 때는 옷을 잠그고 작가 블록을 무작위로 바꿉니다.

### 캐릭터 하나, 의상 여섯 벌, 날씨 네 가지

설정화를 만들 때 옷과 함께 머리 모양, 조명, 구도가 달라지면 비교하기 어렵습니다. 아래처럼 나누고 이번에 바뀔 부분을 정합니다.

- **고정**　얼굴, 머리색, 눈, 작은 장식은 인물 칸에, 화각과 자세, 배경색은 기본 프롬프트에 둡니다.

- **순서**　여섯 벌을 각각 등록합니다. 요청마다 다음 옷으로 넘어가므로 한 번에 네 장을 만들면 같은 옷의 네 가지 결과를 고를 수 있습니다.

- **무작위**　맑음, 비, 눈, 안개 중 하나를 뽑습니다. 낮은 확률로 ‘바람’ 블록을 더해 날리는 목도리, 들리는 옷자락, 낙엽을 넣습니다.

**같은 블록을 두 가지로 씁니다.** 설정화는 날씨를 고정하고 옷마다 한 번씩 그립니다. 일러스트집은 날씨도 바꿉니다. 흰 드레스가 안개에 녹아드는 조합을 발견했다면 둘을 잠그고 구도만 바꿔 보세요. 안개 아래 구두 끝이나 위층에서 내려다본 우산을 그릴 수 있습니다.

24가지를 빠짐없이 보고 싶으면 날씨를 하나씩 고정하고 옷을 한 바퀴 돌립니다. 무작위는 중복될 수 있습니다. 생성 전 현재 규칙으로 네 번 뽑은 텍스트를 Anlas 소모 없이 미리 볼 수 있습니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-sequential.webp"><img src="docs/images/readme/en/blocks-sequential.webp" alt="순서와 다음 항목" width="100%"></a><br><sub>순서와 다음 항목</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/blocks-rules.webp"><img src="docs/images/readme/en/blocks-rules.webp" alt="가중치 분포와 미리보기" width="100%"></a><br><sub>가중치 분포와 미리보기</sub></td>
  </tr>
</table>

### 바로 꺼내 쓰는 화풍 견본집

화풍 블록에 긍정·부정 프롬프트, 설정과 여러 예시를 담습니다. 조합마다 낮, 밤, 얼굴 근접, 여러 사람의 원경을 넣고 가장 특징적인 그림을 표지로 끌어 놓습니다. 야경을 그릴 때 검정 표현을 비교해 보세요. 어두운 부분의 결이 남는지, 먼 불빛이 단색으로 뭉치는지 보고 고를 수 있습니다.

크기와 스텝도 쓰려면 삽입한 뒤 첨부 설정을 적용합니다. 빛 표현만 필요하면 일반 텍스트로 넣고 시험 수정은 임시 블록에서 원본과 비교한 뒤 따로 저장합니다.

</details>

[프롬프트 블록](docs/guide/ko/blocks.md)

<a id="editing"></a>

## 마음에 든 그림 다듬기

표정은 마음에 드는데 손가락이 어색하다면 그 부분만 칠해 다시 그릴 수 있습니다. 세로 그림 양옆으로 창문과 거리, 하늘을 이어 그리면 컴퓨터 배경화면으로 쓸 수 있습니다.

스케치로 구도를 잡고 설정화로 외모를 맞출 수 있습니다. V5에서는 옷 사진을 따로 넣어 마음에 든 외투를 내 캐릭터에게 입혀 볼 수도 있습니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/refs-precise.webp"><img src="docs/images/readme/en/refs-precise.webp" alt="정밀 참조 유형과 강도" width="100%"></a><br><sub>정밀 참조 유형과 강도</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-inpaint.webp"><img src="docs/images/readme/en/tools-inpaint.webp" alt="부분 수정 편집기" width="100%"></a><br><sub>부분 수정 편집기</sub></td>
  </tr>
</table>

<details>
<summary>참조 선택과 화면 확장, 배경 제거, 확대</summary>

### 스케치, 인물 설정화와 의상 자료 나눠 쓰기

위에서 본 스케치, 캐릭터 설정화, 코트 사진이 있다면 스케치는 밑그림, 설정화는 인물 참조, 코트는 V5 의상 참조에 넣습니다. 원래 셔츠가 끼지 않게 인물 쪽 의상 참조는 끕니다. 작은 그림으로 각도와 비율을 먼저 봅니다.

**다른 소재로 색을 옮겨 보세요.** V4·V4.5의 Vibe에서 비 오는 도시를 참조로 실내 정물을 그립니다. 유리잔 가장자리에 간판 같은 푸른 반사가 생길 수도 있습니다. 거리 자체가 너무 묻어나면 강도나 정보 추출량을 줄입니다.

V4.5에서 Vibe와 정밀 참조는 동시에 적용되지 않습니다. V5는 인물, 스타일, 두 가지 결합, 의상 참조의 강도를 따로 정합니다. 활성 정밀 참조는 Turbo에 영향을 주며 부분 수정 중에는 중지됩니다. 효과가 없다면 모델과 적용 상태를 확인합니다.

### 세로 그림 한 장으로 배경, 프로필과 투명 인물 만들기

- **배경 화면**　한쪽만 넓히고 빈 공간과 경계만 칠합니다. 역 지붕, 난간과 전선을 이어 그리며 아이콘 공간을 남깁니다. 선이 어긋나면 복제 도장으로 이은 뒤 질감을 채웁니다.

- **표정 차이**　원본을 두고 감독 도구로 표정을 시험합니다. 눈썹만 바꾸려면 마스크를 눈가로 좁힙니다. 앞머리나 눈 색까지 변하지 않았는지 원본과 비교합니다.

- **투명 인물과 픽셀 소재**　배경을 지우고 체크무늬 위에서 머리카락을 확인합니다. 스마트 선택 범위를 보고 가장자리는 직접 칠합니다. 확대하면 픽셀 크기가 다른 그림에는 로컬 픽셀 정렬을 시험합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-director.webp"><img src="docs/images/readme/en/tools-director.webp" alt="감독 도구" width="100%"></a><br><sub>감독 도구</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/tools-upscale.webp"><img src="docs/images/readme/en/tools-upscale.webp" alt="확대 옵션" width="100%"></a><br><sub>확대 옵션</sub></td>
  </tr>
</table>

확대 전 천, 속눈썹이나 글자 가장자리를 비교 지점으로 정합니다. 내장 Real-ESRGAN부터 쓰고 지원되는 Windows GPU에서는 RTX Video나 SeedVR2도 시험합니다. 추가 모델의 용량과 VRAM을 확인하세요. 선명해지면서 연필의 부드러운 결이 사라질 수도 있어 원본과 나란히 봅니다.

</details>

[이미지 기반 생성, Vibe와 정밀 참조](docs/guide/ko/references.md) · [부분 다시 그리기, 감독 도구와 확대](docs/guide/ko/image-tools.md) · [무한 캔버스와 기록](docs/guide/ko/canvas.md)

<a id="archive"></a>

## 예전 그림 이어 그리기

날짜나 파일명, 캐릭터, 프롬프트로 예전 그림을 찾습니다. 원본을 열어 그림에 저장된 설정을 생성 화면으로 가져옵니다. 같은 화풍으로 다른 인물을 그리려면 작가 태그만 꺼내면 됩니다.

로컬 갤러리에 색인을 만들면 기억나는 장면을 글로 쓰거나 채팅에 남은 작은 그림으로 비슷한 그림을 찾을 수 있습니다. 후보를 한 캔버스에 놓고 확대해 눈빛을, 축소해 전체 배색을 봅니다.

<a href="docs/images/readme/en/gallery.webp"><img src="docs/images/readme/en/gallery.webp" alt="로컬 갤러리와 설정 재사용" width="100%"></a>

<details>
<summary>이미지 검색, 나란히 비교하기와 두 번째 화면 사용</summary>

### 프롬프트가 사라진 그림에서 취향 찾기

작은 인물, 해질 무렵, 유난히 밝은 창 하나가 기억납니다. 날짜도 모르고 프롬프트에 ‘외로움’을 쓴 적도 없습니다. 화면 검색에 장면을 설명하거나 메신저에 남은 작은 사진으로 유사 이미지를 찾습니다. 원본을 찾으면 모델, 작가, 인물 설정과 시드를 확인합니다.

**옆에 뜬 열 장도 보세요.** 밤의 수족관, 비 온 뒤 편의점, 건널목의 기차가 함께 나올 수 있습니다. 주제는 달라도 차가운 색 사이에 따뜻한 빛이 조금씩 남습니다. ‘저 멀리 누군가’라는 모음으로 묶어 두면 다음 설경을 그릴 단서가 됩니다.

로컬 의미 검색은 EmbeddingGemma 2를 씁니다. 태그, 백과, 블록, 갤러리를 따로 색인합니다. 모양은 화면, 작성한 단어는 매개변수, 둘 다 필요하면 종합을 선택합니다. 유사 검색은 단서를 줍니다. 정확한 설정을 읽으려면 정보가 남은 파일이 필요합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/viewer.webp"><img src="docs/images/readme/en/viewer.webp" alt="큰 화면의 설정과 재사용 버튼" width="100%"></a><br><sub>큰 화면의 설정과 재사용 버튼</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/settings-rag.webp"><img src="docs/images/readme/en/settings-rag.webp" alt="의미 검색과 색인 상태" width="100%"></a><br><sub>의미 검색과 색인 상태</sub></td>
  </tr>
</table>

### 캔버스에 시안을 한눈에 펼치기

첫 그림을 고정하고 배치가 쌓이면 Ctrl과 휠로 축소해 작은 상태에서도 실루엣이 읽히는 그림을 찾습니다. 100%로 돌아와 머리카락과 표정을 봅니다. 두 장은 나란히 비교하고 시리즈 전체의 색과 흐름은 슬라이드 쇼로 확인합니다.

양쪽 패널을 끝으로 끌면 작은 도구만 남습니다. 갤러리, 블록, Vibe와 정밀 참조를 독립된 항상 위 창으로 열고 자료를 끌어 바꿉니다. 모니터가 두 대면 주 화면에는 캔버스만 남길 수 있습니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/hero-collapsed.webp"><img src="docs/images/readme/en/hero-collapsed.webp" alt="패널을 접은 캔버스" width="100%"></a><br><sub>패널을 접은 캔버스</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/channel-themes.webp"><img src="docs/images/readme/en/channel-themes.webp" alt="배경 테마" width="100%"></a><br><sub>배경 테마</sub></td>
  </tr>
</table>

실시간 장면 14종과 문자 테마 5종이 있습니다. 따뜻한 색의 인물을 해상 철도와 겨울 황무지에 놓고 주변 밝기에 따라 인상이 어떻게 달라지는지 봅니다. 마지막엔 중립 배경에서 확인합니다. 배경은 표시 전용입니다.

</details>

[로컬 갤러리와 설정 재사용](docs/guide/ko/gallery.md) · [로컬 의미 검색과 유사 이미지 찾기](docs/guide/ko/rag.md) · [무한 캔버스와 기록](docs/guide/ko/canvas.md)

<a id="assistant"></a>

## AI와 다음 장면 구상하기

생성 화면의 NAI Agent에 도구 호출을 지원하는 모델을 연결하면 태그를 찾고 긴 프롬프트를 정리하거나 구도를 제안받을 수 있습니다. 시작과 끝만 있고 중간에 무엇을 그릴지 모를 때 이렇게 물어보세요.

> 소녀가 역으로 달려 들어왔고 다음 그림에선 이미 막차에 타고 있어. 사이에 인물 없는 그림을 한 장 넣어 간신히 탔다는 걸 보여 주고 싶어. 아이디어 세 개를 줘.

개찰구에 남은 반쪽 표, 닫히는 문, 의자에서 물이 뚝뚝 떨어지는 우산 모두 이야기를 이어 줍니다. 우산을 고르면 다음 그림도 떠오릅니다. 다음 날 아침 누가 우산을 주웠을까요?

<a href="docs/images/readme/en/gen-agent.webp"><img src="docs/images/readme/en/gen-agent.webp" alt="캔버스 옆 이미지 도우미" width="100%"></a>

그림을 보여 주려면 이미지 지원 모델이 필요합니다. 인용한 내용은 선택한 서비스에 전송되며 요금은 별도입니다. 제안을 읽고 원하는 문구를 가져올 수 있습니다.

<details>
<summary>도우미에게 보낼 수 있는 요청 더 보기</summary>

### 01　손대기 겁나는 긴 프롬프트 정리

> 현재 문구를 작가, 인물, 의상, 동작, 환경, 빛 임시 블록으로 나눠 줘. 원문, 구분자와 가중치는 유지하고 충돌할 만한 말은 지우지 말고 따로 보여 줘.

분석을 보고 묻기 모드에서 수정을 요청합니다. 차이 카드에서 의도한 단어를 확인합니다. 역광과 얼굴 보조광은 윤곽과 표정을 모두 살리려는 선택일 수 있습니다. 둘을 두고 환경 블록만 꺼 보세요.

### 02　내 갤러리를 자료로 활용

> 내 갤러리에서 이 그림과 비슷한 야경 다섯 장을 찾아 썸네일을 보여 줘. 원본에서 읽은 단어와 화면을 보고 추측한 단어를 나눠 줘. 비슷한 블록도 찾되 수정은 하지 마.

색인이 준비된 갤러리, 블록, 백과, 태그를 함께 찾을 수 있습니다. 여러 장을 모음에 넣기 전에 결과를 봅니다. 이미지 분석에는 시각 모델이 필요하며 외부 서비스에 공유되는 그림과 문맥을 확인하세요.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-tags.webp"><img src="docs/images/readme/en/agent-card-tags.webp" alt="태그 검색 결과" width="100%"></a><br><sub>태그 검색 결과</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-gallery.webp"><img src="docs/images/readme/en/agent-card-gallery.webp" alt="갤러리 일괄 처리 미리보기" width="100%"></a><br><sub>갤러리 일괄 처리 미리보기</sub></td>
  </tr>
</table>

### 03　같은 장면에서 카메라 위치 시험하기

> 인물, 동작, 날씨와 작가는 유지해 줘. 눈높이, 물웅덩이 반사, 차창 너머, 승강장을 내려다보는 시점으로 네 안을 만들고 변경한 부분을 표시해 줘.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-promptset.webp"><img src="docs/images/readme/en/agent-card-promptset.webp" alt="프롬프트 세트" width="100%"></a><br><sub>프롬프트 세트</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/agent-card-diff.webp"><img src="docs/images/readme/en/agent-card-diff.webp" alt="프롬프트 차이" width="100%"></a><br><sub>프롬프트 차이</sub></td>
  </tr>
</table>

항목별 프롬프트, 인물 위치와 설정을 고치고 순서를 블록으로 저장할 수 있습니다. 수정하려면 가져오기를 누릅니다. 장면의 생성은 해당 한 장을 요청합니다. 도우미가 클라우드 이미지 작업을 요청하면 예상액이 0이어도 가격 확인을 받습니다.

</details>

[이미지 도우미 NAI Agent](docs/guide/ko/nai-agent.md)

<a id="stories"></a>

## 삽화로 이야기 만들기

게임 공방에 인물과 배경을 넣고 대사와 선택지, 소리를 붙입니다. 긴 이야기는 이야기 공방에서 캐릭터 설정과 장을 정리한 뒤 개인 서재에서 읽거나 TXT와 EPUB으로 내보낼 수 있습니다.

13층 당직실. 밤 12시 12분에 인터폰이 울립니다. 책상에 당직 일지가 펼쳐져 있습니다. 바로 받을까요, 전 근무자가 쓴 글부터 읽을까요?

<a href="docs/images/studio/workshop-play.png"><img src="docs/images/studio/workshop-play.png" alt="당직실 테스트" width="100%"></a>

이렇게 이어 볼 수 있습니다. 일지를 읽으면 목소리의 주인을 알지만 전화가 끊깁니다. 바로 받으면 문 뒤를 모른 채 열쇠를 얻습니다. 두 길은 같은 복도에 닿습니다. 같은 조명이라도 아는 정보가 다릅니다. 배경을 함께 쓰고 대사, 소리나 표정만 바꿔도 됩니다.

<details>
<summary>캐릭터 두 장으로 게임 만들기와 책 쓰기</summary>

- **그림에서 시작하기**　제작실에서 장면과 선택지를 연결하고 단서 조건과 시간을 정합니다. 미술 목록을 캔버스나 갤러리에서 채우고 표정만 부분 수정해 씁니다.

- **플레이부터 하기**　표준 RP에서 캐릭터 카드와 세계관을 불러오고 NovelAI나 Pi를 진행자로 정합니다. 결정 전에 저장해 대답을 바꿔 보고 인물 관계가 어떻게 달라지는지 봅니다.

- **완성해 공유하기**　테스트 사본으로 두 결말을 확인하고 라이브러리에 반영합니다. 이전 저장은 이전 버전에 두고 새 규칙은 새 게임으로 검증합니다. 미리 쓴 분기는 오프라인에서도 동작합니다. 공유 전 공개 정보와 소재를 확인합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="분기 그래프" width="100%"></a><br><sub>분기 그래프</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/workshop-art.png"><img src="docs/images/studio/workshop-art.png" alt="배경과 인물" width="100%"></a><br><sub>배경과 인물</sub></td>
  </tr>
</table>

### 연작을 한 권의 책으로 만들기

로컬 마크다운 폴더를 열어 본편, 외전, 인물 설정과 메모를 함께 둡니다. 한 권을 지정해 집필하거나 의심되는 문장을 선택해 이전 장을 조사하도록 합니다.

> 7장에서 바다를 본 적이 없다고 말해. 앞 세 장에 직접 바다를 본 묘사가 있는지 원문과 장을 알려 줘. 꿈과 전해 들은 이야기는 따로 표시하고 원고는 그대로 둬.

인용된 문장을 보고 수정할 장을 고릅니다. 장별로 차이를 보고 채택할 수 있습니다. 원고 저장과 서재 갱신은 별개입니다. 초판에 책갈피를 남기고 7장을 세 번 고쳐도 서재에서는 초판을 읽습니다. 완성한 뒤 갱신하거나 TXT와 EPUB로 내보냅니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="작품과 원고" width="100%"></a><br><sub>작품과 원고</sub></td>
    <td width="50%" valign="top"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="개인 서재" width="100%"></a><br><sub>개인 서재</sub></td>
  </tr>
</table>

</details>

[글쓰기와 개인 서재](docs/guide/ko/writing.md) · [게임 라이브러리와 제작](docs/guide/ko/games.md)

<a id="desktop"></a>

## 알아 두면 유용한 기능

- **갤러리 정리**　시간 눈금을 월에서 개별 시각까지 확대합니다. 가로세로가 섞이면 같은 높이 행, 인물 세트는 격자, 세로 그림은 벽돌 보기를 씁니다. 다른 드라이브의 그림도 모음에 함께 둘 수 있습니다.

- **데스크톱**　밝은 테마와 어두운 테마, 5개 언어와 80%–150% 확대를 지원합니다. F1에서 단축키를 확인합니다. Windows는 트레이 시작이 가능합니다. 기기를 바꾸기 전 갤러리와 작업 공간도 별도 백업합니다.

<details>
<summary>창작 통계, 온라인 갤러리와 외부 도구</summary>

- **창작 통계**　달력에서 날짜를 골라 작품, 모델, 자주 쓴 작가와 사용량 추이를 봅니다. 두 달의 즐겨찾기를 비교해 화풍이 바뀌었는지 소재가 달라졌는지 살펴봅니다.

- **외부 도구**　Krita에서 선을 다듬고 MCP, 내장 `studio-bridge`와 스킬로 외부 에이전트에게 자료 검색과 초안을 맡깁니다. 프로젝트 하나만 연결하거나 브리지 설정의 전체 안내로 원고와 게임 소재를 함께 찾을 수 있습니다. 생성은 Studio에서 시작합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="docs/images/readme/en/stats.webp"><img src="docs/images/readme/en/stats.webp" alt="사용량 통계" width="100%"></a><br><sub>사용량 통계</sub></td>
    <td width="50%" valign="top"><a href="docs/images/readme/en/settings-agent.webp"><img src="docs/images/readme/en/settings-agent.webp" alt="도우미와 도구 설정" width="100%"></a><br><sub>도우미와 도구 설정</sub></td>
  </tr>
</table>

**더 둘러보기**　온라인 갤러리에서 AI TAG, Danbooru, Safebooru, Gelbooru를 검색합니다. [리더](docs/images/studio/reading-toc.png), [분기 보기](docs/images/studio/game-branches.png), [외부 연결 설정](docs/external-agent-session-2026-11-13.md)도 확인하세요.

</details>

### 로컬 처리와 온라인 작업 구분

기본 사전, 백과 본문, 갤러리 정리, 독서, 색인 계산과 로컬 확대는 기기에서 처리할 수 있습니다. 구성 요소 다운로드, 온라인 갤러리, 도감과 예시는 인터넷을 씁니다. 생성 서비스에는 프롬프트와 활성 이미지가 전달됩니다. 번역, 이미지 분석과 집필은 설정한 모델에 따라 별도 과금됩니다.

생성 전에 크기, 장수, 스텝, 참조 인코딩과 V5 잔량을 봅니다. Anlas 과다 사용 경고를 켤 수 있습니다. 예상치와 실제 요금이 다를 수 있으니 제공자의 사용 내역을 확인합니다.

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
