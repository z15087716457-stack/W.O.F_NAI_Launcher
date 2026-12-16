[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/16-vibe.md">简体中文</a> · <a href="../zh-TW/16-vibe.md">繁體中文</a> · <a href="../en/16-vibe.md">English</a> · <a href="../ja/16-vibe.md">日本語</a> · <strong>한국어</strong></p>

# 16 · Vibe로 아침 식탁에 야시장 조명 빌리기

차가운 반사광과 종이 입자를 분리해 두 참조의 역할을 봅니다.

**조작 안내**　[이미지 기반 생성, Vibe와 정밀 참조](../../guide/ko/references.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md) · [생성 설정과 다인 구도](../../guide/ko/generation.md)

## 준비

V4 또는 V4.5에서 정밀 참조를 끕니다. A는 푸른 네온 야시장, B는 따뜻한 거친 종이 그림입니다. 모델별 인코딩과 정보 추출량, 비용을 확인하고 재사용할 인코딩을 보관합니다.

### 프롬프트 재료

~~~text
breakfast table, white ceramic plate, boiled egg, stainless steel spoon, linen napkin, plain wall
~~~

## 실습과 비교

**1.** 시드를 고정해 참조 없이 시작합니다. A를 켜고 숟가락의 푸른 선과 벽의 간판을 봅니다. 강도를 기록하고 한 단계 낮춥니다.

**2.** B만 켜고 냅킨과 벽을 확대합니다. 입자 때문에 달걀이 돌처럼 보이면 B를 줄입니다. 각자 고른 강도로 둘을 켭니다.

**3.** 하나를 잠시 제외해 반짝임과 종이결이 따로 사라지는지 봅니다. 모델, 각 추출량과 강도, 활성 상태, 시드와 견본을 남깁니다.

<details>
<summary>Vibe 라이브러리</summary>

<a href="../../images/readme/en/refs-vibe.webp"><img src="../../images/readme/en/refs-vibe.webp" alt="Vibe 라이브러리" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

윗줄은 기준과 야시장, 아랫줄은 종이와 둘 다입니다. 오른쪽 아래만 보라 접시면 조합 영향으로 보고 종이 강도만 낮춥니다.

### 어긋날 때

추출량은 따로 실험하며 재인코딩 비용을 봅니다. V5에는 Vibe가 없어 스타일 참조로 바꾸면 기준부터 다시 잡습니다.

### 한 걸음 더

눈 속 우체통에도 가판대 없이 반사광이 남으면 겨울용으로 저장합니다.

**[남길 기록](README.md#sheet)**　원본 번호 / 처리 순서와 강도 / 확대 결과 / 실제 크기 점검

## 연관 실험

- [17 해파리 빛으로 대합실 짓기](17-material.md)
- [24 채팅 썸네일로 옛 화풍 되살리기](24-revival.md)

---

[← 이전](15-continuity.md) · [이미지 실험](README.md#g4) · [창작 실험실](README.md) · [다음 →](17-material.md)
