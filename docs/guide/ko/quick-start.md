[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/quick-start.md">简体中文</a> · <a href="../zh-TW/quick-start.md">繁體中文</a> · <a href="../en/quick-start.md">English</a> · <a href="../ja/quick-start.md">日本語</a> · <strong>한국어</strong></p>

# 설치와 첫 생성

두 장을 만듭니다. 첫 장으로 계정 연결과 저장 경로를 확인하고, 두 번째는 원본 설정을 불러와 날씨만 바꿉니다.

## 1　다운로드와 설치

**[정식 버전 다운로드](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| 운영체제 | 파일명 끝부분 | 사용 방법 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 권장. 현재 사용자 계정에 설치하고 바로 가기를 만듭니다. |
| Windows 10 / 11 x64 | `_Portable.zip` | 별도 폴더에 압축을 풀고 `nai_launcher.exe`를 실행합니다. |
| macOS 13.5 이상, Apple Silicon 및 Intel | `_macOS_3.0.0_Portable.zip` | 응용 프로그램으로 옮기고, 업데이트할 때는 종료 후 Finder에서 교체합니다. |

기존 버전이 있다면 [백업 안내](faq.md)를 먼저 확인하세요. 첫 실행 경고가 나타나면 다운로드 출처와 체크섬을 확인합니다.

## 2　이미지 생성 서비스 연결

- **NovelAI**　계정으로 로그인하거나 계정 설정에서 Persistent Token을 발급해 로그인 화면에 붙여 넣습니다. 토큰이 채팅이나 캡처에 노출되지 않도록 합니다.

- **호환 서비스**　제공받은 주소와 인증 정보를 입력합니다. 공식 요금 기준 예상치와 실제 청구액은 다를 수 있습니다.

- **게스트**　로그인을 건너뛰고 [태그 백과](tags-wiki.md)나 [갤러리](gallery.md)를 살펴봅니다. 온라인 생성 전에 계정을 연결합니다.

## 3　비 오는 밤의 역 그리기

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/readme/en/hero-dark.webp">
  <img src="../../../docs/images/readme/en/hero.webp" alt="이미지 생성과 무한 캔버스" width="100%">
</picture>

**1.** 생성 화면 왼쪽 위에서 사용 가능한 V5 또는 V4.5, 기본 크기와 한 장을 선택합니다. 아래 문장을 기본 프롬프트에 넣고 인물 칸은 비워 둡니다.

~~~text
train station, night, rain, empty platform, streetlight, reflection, wide shot
~~~

**2.** 생성 버튼 근처의 예상 사용량과 잔액을 확인하고 생성합니다. 캔버스에 결과가 나타나면 오른쪽 기록에서 크게 엽니다.

**3.** 저장소 및 갤러리 설정에서 저장 경로를 확인합니다. 로컬 갤러리에서 원본의 설정을 재사용하고 `rain`을 `snow`로 바꿉니다. 비용을 확인한 후 생성합니다. 화면 캡처에는 보통 설정이 남지 않으므로 원본을 보관하세요.

## 생성 전 무료로 익히는 세 가지 조작

게스트로 작은 폴더를 추가해 날짜 필터와 두 장 비교를 시험합니다. 백과에서 `train station`을 찾고 승강장, 반사, 벤치를 블록에 담습니다. 삽입 후 고정과 무작위를 바꿔 봅니다. 생성 버튼을 누를 필요가 없습니다.

## 짧은 실습

첫 그림은 빈 정류장과 노란 외투로 하고 모델, 크기와 한 장 비용을 적습니다. 오늘 날짜로 원본을 찾아 오른쪽 시드를 확인하고 생성 화면으로 돌아갑니다. 문구를 잊어도 다시 찾을 수 있습니다.

[창작 실험실](../../lab/ko/README.md) · [08 촬영](../../lab/ko/08-camera.md) · [10 배색](../../lab/ko/10-palette.md)

**다음으로**　[생성 설정과 다인 구도](generation.md) · [로컬 갤러리와 설정 재사용](gallery.md) · [비용, 백업과 문제 해결](faq.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
