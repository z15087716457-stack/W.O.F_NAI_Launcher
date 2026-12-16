[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/generation.md">简体中文</a> · <a href="../zh-TW/generation.md">繁體中文</a> · <a href="../en/generation.md">English</a> · <a href="../ja/generation.md">日本語</a> · <strong>한국어</strong></p>

# 생성 설정과 다인 구도

승강장 왼쪽에는 빨간 코트를 입은 사람, 오른쪽에는 파란 우산을 든 사람을 그립니다. 배치를 먼저 정하고 의상을 다듬습니다.

## 공통 장면과 인물 분리

**1.** **기본 프롬프트**　인원, 장소, 시간, 구도, 화풍을 적습니다. 두 사람이 들어가도록 가로형 크기를 고릅니다.

~~~text
2girls, train station, rainy night, full body, wide shot
~~~

**2.** 인물을 두 명 추가하고 각 칸에 특징을 적습니다. 위치를 AI 선택에서 사용자 지정으로 바꾸고 배치 패널에서 두 사람을 좌우로 끌어 놓습니다. 격자 모드에서는 칸 중앙에 맞춰집니다.

~~~text
girl, short black hair, red coat, hands in pockets
girl, long brown hair, holding blue umbrella, white jacket
~~~

**3.** 전체에서 줄일 `text, watermark` 등은 네거티브 프롬프트에, 인물별 제한은 해당 인물 칸에 적습니다. 한 장을 만들어 색 섞임, 겹침, 좌우 위치를 봅니다.

<p align="center"><sub>아래는 도우미의 위치 미리보기입니다. 직접 배치하려면 생성 화면의 위치 패널을 엽니다.</sub></p>

<a href="../../../docs/images/readme/en/agent-card-position.webp"><img src="../../../docs/images/readme/en/agent-card-position.webp" alt="도우미의 인물 위치 미리보기" width="440"></a>

## 한 번에 한 설정씩 비교

- **시드**　마음에 드는 결과의 시드를 고정합니다. 모델, 크기, 샘플러는 그대로 두고 한 단어만 바꿉니다. 시드가 같아도 프롬프트에 따라 구도가 달라질 수 있습니다.

- **가중치**　`red coat`를 선택하고 Alt와 휠로 조금씩 조절합니다. 두 사람 모두 빨개지면 공통 색상 태그를 확인하거나 인물 참조를 씁니다.

- **크기, 스텝, 장수**　기본 스텝으로 한 장부터 시작합니다. 크기에 따라 구도와 장수 제한이 바뀝니다. 스텝, 참조, 장수를 바꾼 뒤 V5 배터리와 Anlas 예상치를 다시 봅니다.

## 인물 칸으로 소품 배치하기

공통 칸에는 위에서 본 나무 탁자와 창문 빛을 적습니다. 기타 유형으로 왼쪽 아래 `open book`, 오른쪽 위 `cup of coffee`를 놓습니다. 자리를 바꾸고 그림자를 비교합니다. 위치는 지침이므로 정확한 간격은 스케치를 밑그림으로 씁니다.

## 짧은 실습

빨간 옷과 파란 우산 초안을 저장하고 위치점만 바꿉니다. 색이 인물을 따라가는지 원래 자리에 남는지 봅니다. 둘 다 우산을 들면 인물 칸보다 공통 동작부터 확인합니다.

[창작 실험실](../../lab/ko/README.md) · [14 관계](../../lab/ko/14-distance.md) · [15 일관성](../../lab/ko/15-continuity.md)

**다음으로**　[자동 완성과 태그 백과](tags-wiki.md) · [이미지 기반 생성, Vibe와 정밀 참조](references.md) · [무한 캔버스와 기록](canvas.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
