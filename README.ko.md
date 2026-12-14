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

<h3 align="center">한 장의 그림에서 한 권의 책으로, 직접 플레이하는 이야기로</h3>

<p align="center">
  <a href="https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest"><img src="https://img.shields.io/github/v/release/z15087716457-stack/W.O.F_NAI_Launcher?label=%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C&color=2f80ed" alt="다운로드"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20x64-0078D4?logo=windows11&logoColor=white" alt="Windows">
  <img src="https://img.shields.io/badge/macOS-13.5%2B%20Universal-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/%EC%9D%B8%ED%84%B0%ED%8E%98%EC%9D%B4%EC%8A%A4%20%EC%96%B8%EC%96%B4-%E7%AE%80%E4%B8%AD%20%2F%20%E7%B9%81%E4%B8%AD%20%2F%20EN%20%2F%20%E6%97%A5%E6%9C%AC%E8%AA%9E%20%2F%20%ED%95%9C%EA%B5%AD%EC%96%B4-555" alt="5가지 인터페이스 언어">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT"></a>
</p>

<p align="center">
  <img src="docs/images/readme/en/hero.webp" alt="W.O.F NAI Studio 이미지 생성 페이지" width="100%">
</p>

W.O.F NAI Studio는 Windows와 macOS용 비공식 NovelAI 데스크톱 클라이언트입니다. 자주 쓰는 프롬프트를 블록으로 저장하고 무한 캔버스에서 고른 그림을 게임에 활용하세요. 로컬 Markdown 폴더에서 원고를 다듬고 내 책장에 올릴 수도 있습니다.

> NovelAI와 무관한 비공식 프로젝트입니다. 본인의 NovelAI 계정을 사용하고 [NovelAI 이용약관](https://novelai.net/terms)을 준수하십시오.

## 다운로드

[Releases](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)에서 시스템에 맞는 최신 버전을 다운로드하세요:

| 파일 | 추천 대상 |
| --- | --- |
| `WOF_NAI_Studio_Windows_<version>_Setup.exe` | **대부분의 Windows 사용자에게 추천.** 관리자 권한 없이 사용자 폴더에 설치되며 시작 메뉴와 바탕 화면 바로가기를 만듭니다. |
| `WOF_NAI_Studio_Windows_<version>_Portable.zip` | 원하는 폴더나 USB에 담아 여러 PC에서 휴대할 때. 압축 해제 후 `nai_launcher.exe`를 실행합니다. |
| `WOF_NAI_Studio_macOS_<version>_Portable.zip` | macOS 13.5 이상 Apple Silicon 및 Intel Mac 공용 유니버설 패키지. |

두 Windows 버전 모두 앱 내 업데이트를 지원합니다. macOS는 Application Support에 데이터를 보관하고 업데이트 시 Finder에서 앱을 교체합니다. 업데이트 전 Windows 실행 파일 옆의 다음 폴더와 외부 원고를 백업하세요. `user-data/` · `agent-data/` · `text-agent-data/` · `writing-studio-data/`

> **미서명 빌드 안내**: Windows 및 macOS 패키지는 아직 정식 코드 서명/Apple 공증이 적용되지 않았습니다. Windows 첫 실행 시 SmartScreen 경고가 뜨면 “추가 정보 → 실행”을 선택하세요. macOS에서는 앱을 우클릭해 “열기”를 선택하거나 “시스템 설정 → 개인정보 보호 및 보안”에서 실행을 허용합니다. 모든 릴리스에는 SHA-256 체크섬이 포함됩니다.
>
> **Windows 포터블 2.2.3 이하에서 첫 업그레이드 시**: 앱을 완전히 종료한 뒤 `user-data/`와 `agent-data/` · `text-agent-data/` · `writing-studio-data/`를 유지한 채 새 버전을 덮어쓰기하세요. 2.2.4 이후부터는 앱 내 업데이트를 바로 사용할 수 있습니다.

## 3.0 출시 후보 버전

이 페이지에서는 3.0을 소개합니다. 위의 다운로드 링크는 최신 정식 버전으로 연결됩니다. [3.0 변경 사항](CHANGELOG.md#300-rc1---2026-12-14)

<table>
  <tr>
    <td width="50%"><a href="docs/images/studio/workspace.png"><img src="docs/images/studio/workspace.png" alt="집필 작업실" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/bookshelf.png"><img src="docs/images/studio/bookshelf.png" alt="내 책장" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b>집필 작업실</b><br>작업 공간 전체를 정리하거나 책 한 권을 선택하세요. 집필과 자료 조사를 나누고 장별로 검토한 뒤 TXT 또는 EPUB로 내보낼 수 있습니다.</td>
    <td valign="top"><b>내 책장</b><br>판본에 맞는 표지와 종이를 고르고 책마다 책갈피와 읽던 위치를 저장합니다.</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/studio/workshop-graph.png"><img src="docs/images/studio/workshop-graph.png" alt="게임 공방" width="100%"></a></td>
    <td width="50%"><a href="docs/images/studio/game-play.png"><img src="docs/images/studio/game-play.png" alt="인터랙티브 모험" width="100%"></a></td>
  </tr>
  <tr>
    <td valign="top"><b>게임 공방</b><br>표준 RP로 바로 시작하거나 장면과 규칙, 화면을 직접 설계하세요. 캔버스나 갤러리에서 의뢰받은 그림을 골라 전달할 수 있습니다.</td>
    <td valign="top"><b>인터랙티브 모험</b><br>게임을 이어 하거나 이전 저장 지점에서 다른 길을 선택하세요. 분기를 미리 작성한 작품은 오프라인으로 플레이할 수 있습니다.</td>
  </tr>
</table>

<sub>3.0 화면은 예시 데이터를 넣어 중국어로 표시했습니다. 일부 이미지 작업 화면은 이전 버전입니다.</sub>

내장 Pi 1.9.0을 사용하거나 이미지, 집필, 게임 작업실에서 외부 Agent용 인계 안내를 복사할 수 있습니다. Krita 연결은 따로 설정합니다.

## 이미지 생성 3단계

1. **로그인**: NovelAI API Token(권장), 계정 비밀번호 또는 호환 서드파티 API로 로그인합니다. 게스트 모드로 로컬 기능을 먼저 둘러볼 수도 있습니다.
2. **생성**: 왼쪽에 프롬프트를 입력하고 `Ctrl+Enter`를 누르면 결과가 중앙 무한 캔버스에 배치됩니다. 좌우 경계선을 가장자리로 드래그하면 프로스트 도크로 접혀 화면 전체로 작품을 감상할 수 있습니다.
3. **축적**: 자주 쓰는 작가 스트링과 품질 태그를 블록으로 저장하거나 법전 도감에서 바로 조합하세요. 생성된 이미지는 로컬 갤러리에 자동 저장되어 언제든 원클릭으로 파라미터를 재사용할 수 있습니다.

자세한 안내는 [빠른 시작](docs/guide/ko/quick-start.md)을 참고하세요.

## 주요 기능

### 무한 캔버스, 프로스트 도크 & 19종 비주얼 배경

<img src="docs/images/readme/en/channel-themes.webp" alt="19종 캔버스 배경 테마 모음" width="100%">

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/hero-collapsed.webp" alt="좌우 접이식 패널과 프로스트 도크"></td>
    <td width="50%"><img src="docs/images/readme/en/channel.webp" alt="캔버스 표시 설정"></td>
  </tr>
  <tr>
    <td>
      <b>접이식 프로스트 도크</b>: 좌우 패널을 임계선 밖으로 드래그해 접으면 양쪽에 반투명 프로스트 도크가 뜹니다. 왼쪽 도크에서 모델 전환·시드 잠금·생성, 오른쪽 도크에서 총 장수와 최근 4장 썸네일을 바로 확인할 수 있습니다.
    </td>
    <td>
      <b>19종 동적 배경</b>: 14종 GPU 실시간 셰이더 월드와 5종 ASCII 아트 테마를 제공하며 시작 시 랜덤 전환, 사이드바 투명도 조절, 배치 타임스탬프를 지원하고 생성 중에도 부드럽게 움직입니다.
    </td>
  </tr>
</table>

생성 결과는 무한 팬/줌 캔버스에 배치별로 정리됩니다(스크롤 이동, `Ctrl+스크롤` 확대/축소, WASD 탐색, Space 길게 눌러 인페인트 원본 비교). → [캔버스 가이드](docs/guide/ko/canvas.md)

### 블록: 한 번 만들고 계속 재사용

<img src="docs/images/readme/en/blocks-library.webp" alt="블록 라이브러리" width="100%">

작가 풀, 품질 태그, 네거티브, 의상 목록을 “블록”으로 저장해 클릭이나 드래그로 삽입합니다. 하나의 블록에 **네거티브, 생성 파라미터, 크롭·드래그 정렬 가능한 다중 미리보기 이미지**를 담아 “화풍 블록”으로 저장하고 한 번에 적용할 수 있으며, 이미지를 끌어다 놓아 바로 새 블록을 만들 수도 있습니다. 세 가지 모드를 지원합니다:

- **고정**: 매번 그대로 삽입(품질·네거티브 태그에 적합).
- **순서**: 생성할 때마다 다음 항목으로 진행(의상 순회, 다막 스토리 전개에 적합).
- **랜덤**: 추출 수, 등장 확률, 가중치 분포로 추첨. 마음에 드는 결과가 나오면 **잠금**으로 고정하고 나머지 블록만 다시 추첨합니다.

긴 프롬프트를 나눠 수정·비교·저장하는 **임시 블록**과 시맨틱 검색도 지원합니다. → [블록 가이드](docs/guide/ko/blocks.md)

### 화풍 유전: 직접 선발과 유전자 제어

<img src="docs/images/readme/en/explore-evolution.webp" alt="화풍 탐색과 직접 선발" width="100%">

어떤 작가 조합이 가장 잘 어울릴지 찾을 때 랜덤 작가 풀에서 후보를 뽑아 마음에 드는 작품으로 진화 라인을 시작할 수 있습니다:

- **직접 선발**: 마음에 드는 자손을 체크하고 현세대 부모를 유지하거나 커스텀 텍스트 부모를 추가해 다음 세대를 만든 뒤, 유전자를 확인하고 생성을 시작합니다.
- **유전자 패널 & 3단계 전략**: 각 작가의 등장 빈도를 확인하며 핵심 작가를 **고정**하거나 원치 않는 작가를 **제외**하고, **발산 / 균형 / 수렴** 모드로 교차·변이·주입 강도를 조절합니다.
- **세대 간 탐색**: 이전 세대를 펼쳐 고정/제외를 조정하거나 추가 추첨할 수 있으며, 이전 세대 후보를 현재 세대와 함께 교배할 수도 있습니다. 완성된 조합은 원클릭으로 블록 저장합니다.

→ [화풍 유전 가이드](docs/guide/ko/style-explore.md)

### 네이티브 법전 도감: 작가 탐색, V5 재현도 & 조합

<img src="docs/images/readme/en/online-codex.webp" alt="온라인 갤러리 · 법전 도감" width="100%">

온라인 갤러리에 네이티브 통합된 **법전 도감(Codex Atlas)**에서 15권의 커뮤니티 법전(단일 작가, 화풍 스트링 모음, 조명·구도집 등)을 바로 탐색합니다:

- **단일 작가 인스펙터**: 화풍 요약, 작품 수, 중앙 가중치, **V5 재현도 평가**, 모델별 예시다중 비교, 수록 스트링 역조회, 최대 20명의 유사 작가를 한눈에 확인합니다.
- **Tag 릴레이 도크**: 선택한 작가와 태그를 하단 릴레이 도크에 모아 가중치 조정·순서 변경·중복 제거·NAI/SD 문법 전환 후 원클릭으로 생성 페이지에 **덮어쓰기 또는 추가**하거나 블록으로 저장합니다.

→ [갤러리 & 법전 가이드](docs/guide/ko/gallery.md)

### 경량 번역, 태그 확장 & 태그 백과

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/translation.webp" alt="프롬프트 이중 언어 번역"></td>
    <td width="50%"><img src="docs/images/readme/en/tag-expansion.webp" alt="태그 확장"></td>
  </tr>
  <tr>
    <td>
      <b>경량 번역 & 번역 블록</b>: 원문 아래에 항목별 경량 번역을 표시하면서(V5 XML 섹션, 산문, 선택형 자동 보완 지원) 원문을 그대로 편집할 수 있으며, 기존 가운데 클릭 번역 블록 모드도 유지됩니다. 생성에는 항상 원문이 사용되며 로컬 태그·Wiki 용어집으로 오역을 방지합니다. → <a href="docs/guide/ko/translation.md">가이드</a>
    </td>
    <td>
      <b>스마트 자동완성 & 태그 확장</b>: 요약 사이드바와 로컬 오타 교정이 포함된 자동완성을 제공합니다. <code>Ctrl+클릭</code>(Mac은 <code>⌘</code>)으로 로컬 검색, <code>Ctrl+드래그</code>로 연관 태그 탐색, 삽화가 포함된 미니 백과를 바로 볼 수 있습니다. → <a href="docs/guide/ko/tags-wiki.md">가이드</a>
    </td>
  </tr>
</table>

<img src="docs/images/readme/en/wiki.webp" alt="태그 백과" width="100%">

**태그 백과**는 오프라인 Danbooru Wiki를 기본 내장해 의미·연관 태그·분류·온디맨드 예시 이미지를 확인하고 원클릭으로 블록에 추가할 수 있으며, 영·일·한 UI에서 대상 언어 캐시 및 영문 원문 요약을 자연스럽게 표시합니다.

### 로컬 시맨틱 검색(RAG): 의미로 찾기

<img src="docs/images/readme/en/settings-rag.webp" alt="시맨틱 검색 설정" width="100%">

선택형 구성 요소로 **EmbeddingGemma 2 원클릭 다운로드·설치**(진행률·검증·이어받기)를 지원합니다. 활성화하면 태그 추천, 태그 백과, 블록 라이브러리, 로컬 갤러리 모두 의미 기반 검색이 가능해 “비 오는 네온 거리” 같은 설명이나 이미지 유사 검색을 기기 내부에서 완전히 오프라인으로 실행합니다. **색인을 구축하면 NAI Agent와 외부 Agent에서도 `studio_search` 도구가 함께 열려** 유사 작품 파라미터 재사용이나 희귀 태그 발굴까지 바로 활용할 수 있습니다. → [시맨틱 검색 가이드](docs/guide/ko/rag.md)

### NAI Agent: 번거로운 작업을 AI 비서에게

<table>
  <tr>
    <td width="62%"><img src="docs/images/readme/en/gen-agent.webp" alt="생성 페이지의 NAI Agent"></td>
    <td width="38%"><img src="docs/images/readme/en/agent-approval.webp" alt="Agent 작업 확인 카드"></td>
  </tr>
</table>

**Pi 1.9.0** 기반 AI 비서를 생성 페이지나 화풍 탐색 우측에 도킹할 수 있습니다. 직접 설정한 LLM 서비스로 프롬프트 수정, 임시 블록 분할, 태그·백과·온라인 갤러리 조회, 블록/갤러리 일괄 정리, 참조 이미지 설정, 생성 준비를 대화로 처리합니다:

- **투명하고 되돌리기 쉬운 변경**: 모든 수정이 diff 카드, 파라미터 카드, 캐릭터 위치 미니맵, 갤러리 배치 카드로 표시되며 개별 또는 일괄 실행 취소를 지원합니다.
- **엄격한 확인 경계**: 읽기 전용/확인/자동/전체 4단계 권한을 제공하며, **Agent가 시작하는 생성 및 클라우드 이미지 도구는 0 비용·전체 권한을 포함해 매번 가격 카드에서 직접 확인**해야 합니다.
- **프롬프트 세트 카드**: 다막 스토리·의상 세트·스토리보드를 한 번에 만들고 장면별로 프롬프트·캐릭터 위치·생성 파라미터를 편집하며, 카드의 “생성” 버튼으로 1장씩 바로 확인·생성합니다.
- **확장성 & 긴 대화 최적화**: Skill, MCP 서버, CodeMode 및 긴 세션 온디맨드 로딩을 지원합니다.

→ [NAI Agent 가이드](docs/guide/ko/nai-agent.md)

### 로컬 갤러리 & 온라인 갤러리

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/gallery.webp" alt="로컬 갤러리"></td>
    <td width="50%"><img src="docs/images/readme/en/online.webp" alt="온라인 갤러리"></td>
  </tr>
</table>

- **로컬 갤러리**: 탐색 소스와 저장 폴더를 분리 관리하며, 이동한 이미지의 분류와 즐겨찾기를 자동 유지합니다. 저스티파이/그리드/메이슨리 레이아웃, 날짜 타임라인, 전체 프롬프트·시맨틱 검색, 중첩 컬렉션, 슬라이드쇼, 2장 비교, 휴지통 복원, 원클릭 파라미터 재사용을 지원합니다.
- **온라인 갤러리**: 네이티브 **법전 도감** 외에도 **AI TAG, Danbooru, Safebooru, Gelbooru**를 지원하며 다중 이미지 페이지별 메타데이터, 랭킹, 즐겨찾기 작가, 블랙리스트, 생성 페이지 전송을 제공합니다.

→ [갤러리 가이드](docs/guide/ko/gallery.md)

### 참조 이미지, 디렉터 도구, 인페인트 & 업스케일

<table>
  <tr>
    <td width="50%"><img src="docs/images/readme/en/tools-inpaint.webp" alt="인페인트 편집기"></td>
    <td width="50%"><img src="docs/images/readme/en/tools-upscale.webp" alt="업스케일"></td>
  </tr>
</table>

- **Vibe 전송 & V5 정밀 참조**: 전용 라이브러리에서 Vibe와 정밀 참조를 관리합니다. V5 전용 **의상** 참조, “의상 동시 참조” 토글, 0–5.0 강도, 최대 16장 활성 참조 및 V4.5/V5 독립 요청 캐시를 완전 지원합니다.
- **디렉터 도구**: 배경 제거, 잡선 정리, 선화 추출, 스케치, 채색, 표정 보정 및 로컬 픽셀 정렬.
- **인페인트 편집기**: 브러시, 스마트 마술봉, 선택 영역, 복제 도장, 레이어를 갖춘 전체 화면 편집기에서 바로 “적용 후 생성”.
- **클라우드 & 로컬 업스케일**: NovelAI 클라우드 2× 업스케일(3MP 상한 정확 안내) 또는 Anlas 소모 없는 로컬 GPU 업스케일(**Real-ESRGAN, NVIDIA RTX Video, SeedVR2**).

→ [이미지 도구 가이드](docs/guide/ko/image-tools.md)

### 그 밖의 기능

- **전체 NovelAI 모델**: V1–V4.5 및 V5(Full / Curated), 다중 캐릭터 및 위치 지정, 투명 배경, 실시간 Anlas 견적, 고비용 경고, 서드파티 호환 API 엔드포인트 감지.
- **독립 리소스 창**: 로컬 갤러리, 블록, Vibe, 정밀 참조를 별도 창으로 띄워 항상 위 고정·원클릭 호출·작업 공간 드래그 지원.
- **통계**: 창작 캘린더, 모델별 출력, 작가 통계, Anlas 소비 차트에서 해당 날짜 작품으로 바로 이동.
- **로컬 브리지 & 외부 Agent**: `studio-bridge`, 외부 MCP, Krita 연동을 제공해 초안 읽기/쓰기 및 Studio 도구·Skill 호출을 지원합니다(실제 생성은 Studio 내에서 실행).
- **데스크톱 완성도**: 80%–150% 통합 UI 배율, Windows 로그인 시 자동 실행 및 구버전 폴더 마이그레이션, `F1` 단축키 커스터마이징, 5개 언어 UI 및 라이트/다크 테마.

## 개인정보 및 네트워크

- 계정 Token, 비밀번호 및 LLM API 키는 OS 보안 저장소에 저장되며 로컬에서만 사용됩니다.
- 네트워크 통신은 NovelAI(또는 설정한 호환 API) 호출, 사용자가 설정한 번역/Agent 모델 서비스, 온라인 갤러리·법전 도감 탐색, 업데이트 확인 및 사용자가 직접 시작한 선택형 구성 요소 다운로드 시에만 발생합니다.
- 시맨틱 검색, 로컬 업스케일, 갤러리 정리는 모두 로컬에서 처리됩니다.
- 자동 번역은 기본 꺼짐이며, 선택형 Danbooru 온라인 연관 태그는 해당 태그만 전송하고 전체 프롬프트는 전송하지 않습니다.

자세한 내용은 [FAQ](docs/guide/ko/faq.md)를 참고하세요.

## 가이드 목록

| 가이드 | 내용 |
| --- | --- |
| [빠른 시작](docs/guide/ko/quick-start.md) | 설치, 로그인, 첫 생성, 프로스트 도크, 데이터 위치 |
| [블록](docs/guide/ko/blocks.md) | 임시 블록, 고정/순서/랜덤, 잠금, 화풍 블록, 다중 미리보기 |
| [화풍 유전](docs/guide/ko/style-explore.md) | 후보 추첨, 직접 선발, 유전자 고정/제외, 이전 세대 보충, 블록 저장 |
| [프롬프트 번역](docs/guide/ko/translation.md) | 경량 번역, 자동 보완, 번역 블록, 용어집 오역 방지 |
| [태그 확장과 태그 백과](docs/guide/ko/tags-wiki.md) | 자동완성, Ctrl 태그 확장, 삽화 미니 백과, 오프라인 백과 |
| [로컬 시맨틱 검색](docs/guide/ko/rag.md) | EmbeddingGemma 2 원클릭 설치, 색인 구축, 유사 이미지 검색 |
| [NAI Agent](docs/guide/ko/nai-agent.md) | 모델 설정, 권한과 가격 확인 카드, 프롬프트 세트, Skill·MCP |
| [무한 캔버스와 비주얼 배경](docs/guide/ko/canvas.md) | 무한 캔버스, 프로스트 도크, 14 실시간 월드 & 5 ASCII 테마 |
| [갤러리와 법전 도감](docs/guide/ko/gallery.md) | 로컬 갤러리 정리, 법전 도감 & Tag 릴레이, 온라인 갤러리 |
| [이미지 도구](docs/guide/ko/image-tools.md) | Vibe·V5 정밀 참조, 디렉터 도구, 인페인트, 업스케일 |
| [FAQ](docs/guide/ko/faq.md) | 미서명 실행 안내, 백업·마이그레이션, Anlas 계산, 개인정보 |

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
- 네이티브 법전 도감은 커뮤니티에서 관리하는 QuickTagCloud 법전 데이터를 활용합니다. 모든 정리자분들께 감사드립니다.
- NAI Agent는 [Pi](https://github.com/earendil-works/pi)(MIT)를 기반으로 합니다.
- 본 프로젝트는 [MIT License](LICENSE)로 공개됩니다. 동봉된 데이터·글꼴·구성 요소의 라이선스는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 확인하세요.

이 README의 UI 스크린샷은 격리된 샘플 데이터로 실제 프로덕션 위젯을 렌더링한 이미지입니다(내장 정적 배경 썸네일 합성 포함). 예시 프롬프트와 작가 이름은 모두 가상의 데이터입니다.
