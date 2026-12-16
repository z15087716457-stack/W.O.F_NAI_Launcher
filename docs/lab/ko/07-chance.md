[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/07-chance.md">简体中文</a> · <a href="../zh-TW/07-chance.md">繁體中文</a> · <a href="../en/07-chance.md">English</a> · <a href="../ja/07-chance.md">日本語</a> · <strong>한국어</strong></p>

# 07 · 일상 그림에 낮은 확률의 사건 숨기기

평범한 골목에 가끔 두 번째 달을 띄워 다음 이야기의 시작을 만듭니다.

**조작 안내**　[프롬프트 블록](../../guide/ko/blocks.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md) · [로컬 갤러리와 설정 재사용](../../guide/ko/gallery.md)

## 준비

첫 줄은 기본 칸, 나머지 세 줄은 무작위 사건 블록에 넣어 하나씩 뽑습니다. 등장 확률과 강조 가중치는 따로 조절합니다.

### 프롬프트 재료

~~~text
quiet street corner, closed bakery, evening sky, reflective windows
1::two moons, pale sky::
1::paper fish floating in the air::
1::a single glowing footprint, sidewalk::
~~~

## 실습과 비교

**1.** 확률을 최대로 두고 글 미리보기에서 한 사건을 확인한 뒤 모델이 그릴 수 있는지 시험합니다. 달을 위해 하늘을 넓게 둡니다.

**2.** 연습값으로 블록 전체 확률을 15%로 둡니다. 최종 문구에 들어가도 그림에 안 보일 수 있습니다. ‘문구 포함’과 ‘화면 표시’를 구분합니다.

**3.** 쌍달이 나오면 잠그고 쇼윈도 반사에만 두 번째 달을 남겨 봅니다. 다음 날 문을 여는 장면에 밤의 흔적 하나를 둡니다.

<details>
<summary>블록 사이드바</summary>

<a href="../../images/readme/en/blocks-dock.webp"><img src="../../images/readme/en/blocks-dock.webp" alt="블록 사이드바" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

독립이라면 15% 블록이 열 번 안 뜰 확률은 0.85¹⁰ ≈ 19.7%입니다. 세 항목이 균등하면 쌍달 문구는 매번 5%이며 한 요청의 그림은 추첨을 공유합니다.

### 어긋날 때

몇 번 연속 안 나와도 확인할 항목을 고정하면 됩니다. 동시에 일어나면 안 되는 사건은 한 묶음에서 하나만 뽑습니다.

### 한 걸음 더

기본 그림을 두고 한 곳만 다시 그려 틀린 그림 찾기를 만듭니다. 사건 블록은 ‘다시 보게 만드는 것’으로 저장합니다.

**[남길 기록](README.md#sheet)**　고정 블록 / 변경 줄 또는 추첨 결과 / 예상 장면 / 첫눈에 본 것

## 연관 실험

- [06 바다가 없는 도시에서 사람이 사는 항구 만들기](06-world-draw.md)
- [26 아트 디렉터와 기획하는 바다 우체국의 열두 달](26-direction.md)

---

[← 이전](06-world-draw.md) · [프롬프트 창작](README.md#g2) · [창작 실험실](README.md) · [다음 →](08-camera.md)
