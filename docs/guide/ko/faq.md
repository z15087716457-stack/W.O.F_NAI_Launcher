[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/faq.md">简体中文</a> · <a href="../zh-TW/faq.md">繁體中文</a> · <a href="../en/faq.md">English</a> · <a href="../ja/faq.md">日本語</a> · <strong>한국어</strong></p>

# 비용, 백업과 문제 해결

## 업데이트 전 무엇을 백업하나요?

**1.** 작업을 저장하고 트레이에서도 종료합니다. Windows는 프로그램 옆에 있는 아래 폴더를 다른 곳에 복사합니다. macOS는 사용자 Library의 Application Support 안에 있는 앱 데이터를 백업합니다.

~~~text
user-data/
agent-data/
text-agent-data/
writing-studio-data/
~~~

**2.** 별도 갤러리 폴더, 외부 마크다운, 작업 공간과 미디어도 복사합니다. 복사한 원본과 한 장의 글을 열어 확인합니다. 특히 이전 버전 제거 전에는 백업을 보관합니다.

**3.** 이전 라이브러리는 첫 실행 시 색인을 백업하고 v12로 이전합니다. 이전 앱은 새 DB를 읽지 못할 수 있으므로 같은 시점의 DB, 미디어와 원고를 보관합니다.

## 어떤 패키지로 업데이트하나요?

**[정식 버전 다운로드](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/releases/latest)**

| 운영체제 | 파일명 끝부분 | 사용 방법 |
| --- | --- | --- |
| Windows 10 / 11 x64 | `_Setup.exe` | 권장. 현재 사용자 계정에 설치하고 바로 가기를 만듭니다. |
| Windows 10 / 11 x64 | `_Portable.zip` | 별도 폴더에 압축을 풀고 `nai_launcher.exe`를 실행합니다. |
| macOS 13.5 이상, Apple Silicon 및 Intel | `_macOS_3.0.0_Portable.zip` | 응용 프로그램으로 옮기고, 업데이트할 때는 종료 후 Finder에서 교체합니다. |

Windows 설치형과 2.2.4 이후 포터블은 앱 내 업데이트를 지원합니다. 더 오래된 포터블은 데이터 폴더를 유지해 수동으로 업데이트합니다. 이전 설치 경로는 백업 및 초기화 설정에서 확인합니다. Mac은 종료 후 Finder에서 교체합니다.

Windows에 알 수 없는 게시자가 표시될 수 있습니다. Mac 빌드는 Apple 공증 전입니다. 저장소, 버전, 파일명과 릴리스의 SHA-256을 확인합니다. 값이 다르면 중단합니다.

## 비용이나 장수 제한이 달라진 이유는?

모델, 해상도, 스텝, 장수와 참조 인코딩을 확인합니다. 크기에 따라 배치 한도가 바뀝니다. V5 배터리와 Anlas 전환에 주의합니다. 호환 서비스는 자체 요금을 적용하고 번역과 도우미는 별도 비용이 들 수 있습니다. 로컬 확대와 검색은 Anlas를 소모하지 않습니다.

<a href="../../../docs/images/readme/en/stats.webp"><img src="../../../docs/images/readme/en/stats.webp" alt="사용량 통계" width="100%"></a>

## 로그인이나 생성이 멈추면 어떻게 하나요?

문제가 난 서비스의 계정, 주소, 네트워크를 확인합니다. 시간 초과 후에는 기록과 사용량을 보고 다시 시도합니다. 생성 서비스에는 프롬프트와 활성 이미지, 온라인 검색에는 검색어, 외부 도우미에는 공유한 문맥이 전달됩니다.

[GitHub Issues](https://github.com/z15087716457-stack/W.O.F_NAI_Launcher/issues)에 버전, OS, 설치 방식, 재현 단계와 민감 정보를 지운 오류를 올립니다. 토큰, 키, 개인 경로와 미공개 작품은 가려 주세요.

## 재현 가능한 문제 제보

예시는 ‘Windows 포터블 3.0에서 PNG를 가져올 때 프롬프트만 고르고 시드를 껐는데 값이 바뀌었습니다’와 같습니다. 발생 빈도와 모델을 적습니다. 설명용 예시이며 재현 가능한 최소한의 공개 자료를 사용합니다.

## 짧은 실습

원본을 덮지 않고 다른 곳에서 백업 PNG와 원고를 열어 크기와 본문, 외부 그림을 봅니다. 버전과 백업 날짜를 기록합니다. 결제 확인용 시간과 서비스 기록은 공유 전 계정과 키를 가립니다.

[창작 실험실](../../lab/ko/README.md) · [23 습관](../../lab/ko/23-habits.md) · [28 소재 관리](../../lab/ko/28-curator.md)

**다음으로**　[설치와 첫 생성](quick-start.md) · [로컬 갤러리와 설정 재사용](gallery.md) · [이미지 도우미 NAI Agent](nai-agent.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
