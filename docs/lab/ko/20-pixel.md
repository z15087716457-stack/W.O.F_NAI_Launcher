[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/20-pixel.md">简体中文</a> · <a href="../zh-TW/20-pixel.md">繁體中文</a> · <a href="../en/20-pixel.md">English</a> · <a href="../ja/20-pixel.md">日本語</a> · <strong>한국어</strong></p>

# 20 · 인벤토리에서 구분되는 픽셀 열쇠 세 개

32 × 32에서 살아남는 장식만 골라 격자와 윤곽, 인식 순서를 확인합니다.

**조작 안내**　[부분 다시 그리기, 감독 도구와 확대](../../guide/ko/image-tools.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md) · [게임 라이브러리와 제작](../../guide/ko/games.md)

## 준비

시계탑, 온실, 부두 문을 가정합니다. 첫 줄에 아래 손잡이 하나를 붙여 먼저 한 개를 완성합니다.

### 프롬프트 재료

~~~text
pixel art, single brass key, centered, upright, limited palette, plain background
round clock face handle
leaf shaped handle
anchor shaped handle
~~~

## 실습과 비교

**1.** 확대해 픽셀 덩어리 크기를 봅니다. 로컬 픽셀 정렬 전후의 계단선, 외딴 점, 이빨 틈을 비교합니다.

**2.** 픽셀 편집기에서 축과 여백을 맞추고 최근접 보간으로 32 × 32에 맞춰 얇은 이빨을 고칩니다. 뺄 장식은 직접 고릅니다.

**3.** 검은 실루엣과 밝고 어두운 칸에서 문 이름을 맞힙니다. 색에만 의존하면 잎을 늘이고 닻 끝을 벌립니다.

<details>
<summary>확대 옵션</summary>

<a href="../../images/readme/en/tools-upscale.webp"><img src="../../images/readme/en/tools-upscale.webp" alt="확대 옵션" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

32칸 양쪽 두 칸씩 비워 최대 폭은 28칸입니다. 닻 끝이 넘치면 전체보다 끝을 줄여 크기를 맞춥니다.

### 어긋날 때

구멍이 메워지면 테두리 장식을 줄이고 구멍을 키웁니다. 보정을 끄고 1배와 정수 배율로 봅니다.

### 한 걸음 더

문 위에 손잡이 윤곽을 새기고 귀퉁이가 깨진 예비 열쇠로 혼선을 줍니다.

**[남길 기록](README.md#sheet)**　원본 번호 / 처리 순서와 강도 / 확대 결과 / 실제 크기 점검

## 연관 실험

- [19 유리 등불의 투명 영역 살리기](19-alpha.md)
- [32 대합실 하나로 비주얼 노벨 결말 두 개 만들기](32-visual-novel.md)

---

[← 이전](19-alpha.md) · [이미지 실험](README.md#g4) · [창작 실험실](README.md) · [다음 →](21-taste.md)
