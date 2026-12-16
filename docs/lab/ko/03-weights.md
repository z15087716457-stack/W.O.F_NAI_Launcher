[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/03-weights.md">简体中文</a> · <a href="../zh-TW/03-weights.md">繁體中文</a> · <a href="../en/03-weights.md">English</a> · <a href="../ja/03-weights.md">日本語</a> · <strong>한국어</strong></p>

# 03 · 작가 가중치를 올리면 선보다 먼저 무엇이 바뀔까

연필 결이 남고 그림자가 뭉치지 않는 구간을 세 단계로 비교합니다.

**조작 안내**　[프롬프트 블록](../../guide/ko/blocks.md) · [법전 도감과 온라인 갤러리](../../guide/ko/codex.md) · [생성 설정과 다인 구도](../../guide/ko/generation.md)

## 준비

주 작가는 고정하고 다른 한 명만 가중치를 바꿀 항목으로 둡니다. 첫 줄로 공통 실험을 하고 나머지 두 줄은 같은 조합의 추가 시험에 씁니다.

### 프롬프트 재료

~~~text
pencil drawing, ceramic cup, handle, folded napkin, cast shadow
pencil drawing, wire basket, white cloth, cast shadow
pencil drawing, curly hair, white collar, side light
~~~

## 실습과 비교

**1.** 도크나 편집기에서 두 번째 작가를 0.7, 1.0, 1.3으로 바꿉니다. 같은 시드와 크기로 한 장씩 만듭니다. 숫자는 메모에 남기고 일반 단어로 넣지 않습니다.

**2.** 손잡이 안쪽 빈 공간과 냅킨 그림자의 빗금을 차례로 봅니다. 각각 어느 단계에서 달라졌는지 적습니다. 손잡이는 선명한데 종이 결부터 사라질 수 있습니다.

**3.** 1.0은 옅고 1.3은 진하면 중간값 1.15만 더 봅니다. 범위를 무작위 블록의 최솟값, 대표값, 최댓값에 넣고 네 번 미리 봅니다.

<details>
<summary>가중치 분포와 미리보기</summary>

<a href="../../images/readme/en/blocks-rules.webp"><img src="../../images/readme/en/blocks-rules.webp" alt="가중치 분포와 미리보기" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

예를 들어 0.7은 구멍 유지와 평평한 그림자, 1.0은 빗금, 1.3은 막힌 손잡이입니다. 만화라면 1.0에서 인쇄 크기 뭉침도 봅니다.

### 어긋날 때

차이가 없으면 중복 태그와 블록 활성 여부를 봅니다. 중간 단계가 가장 강하면 시드를 바꿉니다. 시각적 변화가 일정하지 않을 수 있습니다.

### 한 걸음 더

철사와 곱슬머리에도 중간값을 적용합니다. 촘촘한 선이 뭉치면 복잡한 질감용 약한 버전을 따로 저장합니다.

**[남길 기록](README.md#sheet)**　실제 작가 조합과 가중치 / 비교 번호 / 다른 소재에도 남는 특징

## 연관 실험

- [02 작가 제거 실험으로 유리의 투명감 추적하기](02-ablation.md)
- [05 낯선 조합으로 폐공장을 그림책처럼 그리기](05-collisions.md)

---

[← 이전](02-ablation.md) · [화풍 연구](README.md#g1) · [창작 실험실](README.md) · [다음 →](04-transfer.md)
