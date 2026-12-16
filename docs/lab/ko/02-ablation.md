[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/02-ablation.md">简体中文</a> · <a href="../zh-TW/02-ablation.md">繁體中文</a> · <a href="../en/02-ablation.md">English</a> · <a href="../ja/02-ablation.md">日本語</a> · <strong>한국어</strong></p>

# 02 · 작가 제거 실험으로 유리의 투명감 추적하기

태그를 하나씩 빼고 되돌려 한 작가의 특징과 두 작가가 만날 때 생기는 효과를 구분합니다.

**조작 안내**　[화풍 탐색과 선발](../../guide/ko/style-explore.md) · [프롬프트 블록](../../guide/ko/blocks.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md)

## 준비

원본 설정을 불러와 전체 조합을 저장합니다. 작가 네 명에 원래 순서대로 A부터 D까지 메모용 이름을 붙입니다. 필요하면 아래 정물을 씁니다.

### 프롬프트 재료

~~~text
still life, glass bottle, striped cloth behind glass, single pear, plain wall, morning light
~~~

## 실습과 비교

**1.** 네 명을 임시 블록으로 나누고 시드를 고정해 전체 조합을 보관합니다. 병 너머 줄무늬가 굴절되어 보이는지를 투명감의 기준으로 정합니다.

**2.** 전체에서 A만 끄고 복원한 뒤 B만 끕니다. 처음에는 이 두 번이면 충분합니다. 고정한 그림을 같은 배율로 놓고 병 중앙과 가장자리만 비교합니다.

**3.** 둘 다 굴절이 사라지면 C와 D에서 A, B를 차례로 복구합니다. 차이가 큰 조합을 새 시드로 재확인합니다. 주변 괄호와 가중치, 순서는 보존합니다.

<details>
<summary>선택 항목 고정</summary>

<a href="../../images/readme/en/blocks-locked.webp"><img src="../../images/readme/en/blocks-locked.webp" alt="선택 항목 고정" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

ABCD와 BCD에만 굴절이 있고 ACD와 CD에는 없다면 B 단독과 작가 없는 기준을 비교합니다. 단독 효과는 아직 미확인입니다.

### 어긋날 때

A를 뺐더니 병까지 사라지면 ‘구도 변경’으로 기록하고 배경을 단순화합니다. 시드별 결과가 엇갈리면 그 조건도 남깁니다.

### 한 걸음 더

젖은 타일로 바꿔 밝은 점만 남으면 반짝임의 특징일 수 있습니다. 굴절과 하이라이트를 별개로 기록합니다.

**[남길 기록](README.md#sheet)**　실제 작가 조합과 가중치 / 비교 번호 / 다른 소재에도 남는 특징

## 연관 실험

- [03 작가 가중치를 올리면 선보다 먼저 무엇이 바뀔까](03-weights.md)
- [04 여덟 가지 소재로 화풍의 범용성 확인하기](04-transfer.md)

---

[← 이전](01-breed.md) · [화풍 연구](README.md#g1) · [창작 실험실](README.md) · [다음 →](03-weights.md)
