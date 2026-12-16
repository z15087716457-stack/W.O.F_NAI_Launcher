[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/translation.md">简体中文</a> · <a href="../zh-TW/translation.md">繁體中文</a> · <a href="../en/translation.md">English</a> · <a href="../ja/translation.md">日本語</a> · <strong>한국어</strong></p>

# 프롬프트 번역

영문 원문 옆에서 뜻을 확인합니다. 생성과 복사에는 원문을 씁니다. 단어 하나는 오프라인 백과에서도 찾을 수 있습니다.

## 번역 설정

**1.** 모델 및 API 설정에서 제공자, 주소와 인증 정보를 입력하고 텍스트 모델을 고릅니다. 실행 중인 로컬 Ollama도 연결할 수 있습니다.

**2.** 기능 할당에서 프롬프트 번역 모델을 지정합니다. 태그와 백과 번역은 별도입니다. 원격 모델을 쓰면 번역할 내용이 전송되며 요금은 제공자 기준입니다.

<a href="../../../docs/images/readme/en/settings-models.webp"><img src="../../../docs/images/readme/en/settings-models.webp" alt="모델 할당" width="100%"></a>

## 두 가지 모드 비교

- **경량 번역**　도구 모음에서 선택하고 `rain, warm light, wet pavement`를 번역합니다. `warm`을 `cold`로 바꾸고 표시된 새 내용과 변경분만 다시 번역합니다. 기존 번역은 유지됩니다.

- **번역 블록**　번역 옆 메뉴에서 전환하고 번역문을 눌러 양방향 편집기를 엽니다. 영어로 변환한 뒤 고유명사, 숫자, 가중치를 확인하고 적용합니다. 가운데 버튼으로 원문과 번역을 전환합니다.

<a href="../../../docs/images/readme/en/translation.webp"><img src="../../../docs/images/readme/en/translation.webp" alt="프롬프트 번역" width="100%"></a>

자동 보완 번역은 기본으로 꺼져 있습니다. 켜면 입력 후 캐시를 확인해 변경분을 번역합니다. 작가명이 잘못 번역되면 분류, 별칭, 일치한 용어를 확인합니다. 응답이 없으면 모델 할당과 제공자 오류를 확인합니다.

## 가중치가 있는 이전 프롬프트 읽기

`1.2::warm light, window light::`를 번역하고 숫자와 구분자를 확인합니다. 두 번째 표현만 바꾸고 다시 번역합니다. 보통명사와 같은 작가명은 백과에서 분류를 확인한 뒤 철자를 유지합니다.

## 짧은 실습

‘유리 속 사람을 본다’를 건너편 타인과 자신의 반사상으로 나눠 번역합니다. 인원수와 시선, 유리 어느 쪽인지 확인한 뒤 가중치를 조절합니다.

[창작 실험실](../../lab/ko/README.md) · [06 세계 추첨](../../lab/ko/06-world-draw.md) · [08 촬영](../../lab/ko/08-camera.md)

**다음으로**　[자동 완성과 태그 백과](tags-wiki.md) · [프롬프트 블록](blocks.md) · [이미지 도우미 NAI Agent](nai-agent.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
