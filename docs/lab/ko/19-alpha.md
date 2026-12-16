[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/19-alpha.md">简体中文</a> · <a href="../zh-TW/19-alpha.md">繁體中文</a> · <a href="../en/19-alpha.md">English</a> · <a href="../ja/19-alpha.md">日本語</a> · <strong>한국어</strong></p>

# 19 · 유리 등불의 투명 영역 살리기

검정, 흰색, 유색 바탕으로 흰 테두리와 구멍, 사라진 끈을 찾습니다.

**조작 안내**　[부분 다시 그리기, 감독 도구와 확대](../../guide/ko/image-tools.md) · [게임 라이브러리와 제작](../../guide/ko/games.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md)

## 준비

손잡이가 뚫린 등불 원본을 남깁니다. 손잡이 구멍, 반투명 유리, 불투명 금속틀을 먼저 구분합니다.

### 프롬프트 재료

~~~text
single glass lantern, thin red cord, brass frame, isolated, plain background, no shadow
~~~

## 실습과 비교

**1.** 배경 제거 후 체크무늬에서 윤곽을 따라갑니다. 손잡이 뿌리와 매듭을 확대해 끊긴 곳과 잔여색을 봅니다.

**2.** 투명 PNG를 Krita 등에서 열어 검정 바탕에서 밝은 테두리, 흰색에서 어두운 선, 진한 파랑에서 잿빛 유리를 찾습니다.

**3.** 원본에서 끈을 되살립니다. 틀과 하이라이트를 보존하고 레이어 마스크로 유리 안쪽을 조절한 뒤 게임 속 낮과 밤에 실크기로 봅니다.

<details>
<summary>감독 도구</summary>

<a href="../../images/readme/en/tools-director.webp"><img src="../../images/readme/en/tools-director.webp" alt="감독 도구" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

검정에서만 흰 선이면 밝은 바탕 잔여색을, 양쪽 모두 끈이 끊기면 원본과 배경색을 봅니다.

### 어긋날 때

알파만으로 굴절을 재현하기 어렵습니다. 조명 차가 크면 유리 레이어를 따로 둡니다.

### 한 걸음 더

켜짐, 꺼짐, 균열 세 버전의 고리 좌표를 맞춰 퍼즐 단서로 씁니다.

**[남길 기록](README.md#sheet)**　원본 번호 / 처리 순서와 강도 / 확대 결과 / 실제 크기 점검

## 연관 실험

- [13 “알아”를 세 가지 표정으로](13-expressions.md)
- [20 인벤토리에서 구분되는 픽셀 열쇠 세 개](20-pixel.md)

---

[← 이전](18-sketch.md) · [이미지 실험](README.md#g4) · [창작 실험실](README.md) · [다음 →](20-pixel.md)
