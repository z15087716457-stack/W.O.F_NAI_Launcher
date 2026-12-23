[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/translation.md">简体中文</a> · <a href="../zh-TW/translation.md">繁體中文</a> · <a href="../en/translation.md">English</a> · <a href="../ja/translation.md">日本語</a> · <strong>한국어</strong></p>

# 프롬프트 번역

영문 원문 옆에서 뜻을 확인합니다. 생성과 복사에는 원문을 씁니다. 단어 하나는 오프라인 백과에서도 찾을 수 있습니다.

## 경량 번역

경량 번역은 기본으로 켜져 있습니다. 태그와 정확히 일치하는 로컬 번역을 아래에 표시하며 번역 아이콘으로 켜고 끌 수 있습니다. 번역 블록은 모델 번역과 양방향 편집을 지원합니다.

`1girl, 1.2::blue eyes::, long hair`를 입력해 보세요. `blue eyes`와 `blue_eyes`는 같은 태그로 인식됩니다. 기기에 저장된 한국어 번역이 없으면 원문만 표시하며 모델에 요청하지 않습니다.

## 번역 블록용 모델 설정

**1.** 모델 및 API 설정에서 제공자, 주소와 인증 정보를 입력하고 텍스트 모델을 고릅니다. 실행 중인 로컬 Ollama도 연결할 수 있습니다.

**2.** 기능 할당에서 프롬프트 번역 모델을 지정합니다. 태그와 백과 번역은 별도입니다. 원격 모델을 쓰면 번역할 내용이 전송되며 요금은 제공자 기준입니다.

<a href="../../../docs/images/readme/en/settings-models.webp"><img src="../../../docs/images/readme/en/settings-models.webp" alt="모델 할당" width="100%"></a>

## 번역 블록 사용법

- **번역 블록**　번역 옆 메뉴에서 전환하고 번역문을 눌러 양방향 편집기를 엽니다. 영어로 변환한 뒤 고유명사, 숫자, 가중치를 확인하고 적용합니다. 가운데 버튼으로 원문과 번역을 전환합니다.

<a href="../../../docs/images/readme/en/translation.webp"><img src="../../../docs/images/readme/en/translation.webp" alt="프롬프트 번역" width="100%"></a>

이미지는 이전 버전의 화면입니다. 문맥에 맞게 문장을 번역하려면 번역 블록으로 전환하세요.

**다음으로**　[자동 완성과 태그 백과](tags-wiki.md) · [프롬프트 블록](blocks.md) · [이미지 도우미 NAI Agent](nai-agent.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
