[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/04-transfer.md">简体中文</a> · <a href="../zh-TW/04-transfer.md">繁體中文</a> · <a href="../en/04-transfer.md">English</a> · <a href="../ja/04-transfer.md">日本語</a> · <strong>한국어</strong></p>

# 04 · 여덟 가지 소재로 화풍의 범용성 확인하기

우연히 잘 나온 한 장과 특화 소재, 반복되는 특징을 구분한 화풍 카드를 만듭니다.

**조작 안내**　[화풍 탐색과 선발](../../guide/ko/style-explore.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md) · [이미지 도우미 NAI Agent](../../guide/ko/nai-agent.md)

## 준비

화풍 블록을 복제해 작가와 재료를 유지합니다. 인물, 풍경, 사물이 제외되는지 확인하고 원래 장면에만 필요한 조건은 별도 블록으로 빼서 끕니다.

### 프롬프트 재료

~~~text
1::portrait, plain white background, freckles::
1::full body, standing, long coat, boots::
1::two adults, passing a folded map::
1::city street, night, neon reflections::
1::mountain valley, layers of fog::
1::still life, brass kettle, linen::
1::runner, mid stride, low angle::
1::minimal poster, paper boat, large empty space::
~~~

## 실습과 비교

**1.** 각 줄을 순서 블록 한 항목으로 넣습니다. 얼굴, 밤거리, 주전자부터 같은 화면비와 모델로 따로 요청합니다. 공통점을 말하기 어렵다면 원본부터 다시 봅니다.

**2.** 윤곽의 단단함, 그림자 색, 여백 처리 세 칸을 적습니다. 인물과 정물에 공통된 부분을 표시하고 나머지 다섯 장면을 고릅니다.

**3.** 강점과 약점 각 한 장면을 두 번째 시드로 다시 봅니다. 대표 표지 뒤에 강점과 실패 예시를 붙이고 모델, 크기와 조건을 적습니다.

<details>
<summary>미리보기가 있는 블록 보관함</summary>

<a href="../../images/readme/en/blocks-library.webp"><img src="../../images/readme/en/blocks-library.webp" alt="미리보기가 있는 블록 보관함" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

얼굴과 주전자는 청회색 그림자, 밤거리는 보라라면 안개 계곡의 넓은 어둠에 청회색이 남는지 봅니다.

### 어긋날 때

지도 전달 동작이 무너지면 나란히 세웁니다. 포스터가 복잡하면 세부 묘사 태그를 확인합니다. 동작 실패와 화풍 변화를 따로 적습니다.

### 한 걸음 더

비슷한 예전 작품 두 장을 섞고 친구에게 분류 기준을 물어보세요. 맨 먼저 보인 특징이 블록 이름이 됩니다.

**[남길 기록](README.md#sheet)**　실제 작가 조합과 가중치 / 비교 번호 / 다른 소재에도 남는 특징

## 연관 실험

- [01 두 계보로 나만의 화풍 키우기](01-breed.md)
- [12 외투 한 벌과 세 명의 주인](12-wardrobe.md)

---

[← 이전](03-weights.md) · [화풍 연구](README.md#g1) · [창작 실험실](README.md) · [다음 →](05-collisions.md)
