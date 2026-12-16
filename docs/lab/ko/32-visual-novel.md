[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/32-visual-novel.md">简体中文</a> · <a href="../zh-TW/32-visual-novel.md">繁體中文</a> · <a href="../en/32-visual-novel.md">English</a> · <a href="../ja/32-visual-novel.md">日本語</a> · <strong>한국어</strong></p>

# 32 · 대합실 하나로 비주얼 노벨 결말 두 개 만들기

배경 하나와 입상 두 장, 뱃고동으로 저장하고 다시 할 선택을 만듭니다.

**조작 안내**　[게임 라이브러리와 제작](../../guide/ko/games.md) · [부분 다시 그리기, 감독 도구와 확대](../../guide/ko/image-tools.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md)

## 준비

게임 공방에서 마지막 배를 타는 프로젝트를 엽니다. 조는 직원과 시계를 보는 승객, 아래 대사 공간을 준비합니다.

### 프롬프트 재료

~~~text
empty ferry terminal, evening, wall clock, empty foreground, wide shot
sleepy ticket clerk, navy uniform, waist up, plain background
anxious traveler, yellow coat, looking up, waist up, plain background
~~~

## 실습과 비교

**1.** 각 줄은 별도 미술 요청입니다. 시계를 둘 사이에 두고 하나씩 시험 적용합니다. 시선을 맞추고 창구를 가리지 않게 높이를 조절합니다.

**2.** 입구에서 직원 깨우기와 승객 따라가기를 개찰구로 연결합니다. 직원을 깨우면 교환 단서를 주고 그때만 영수증 선택을 엽니다. 다른 길은 떠나는 배와 재시도 힌트를 둡니다.

**3.** 분기 직전에 저장해 두 길을 봅니다. 개찰구에서 뱃고동을 넣고 음소거해도 출항을 아는지 확인합니다. 로컬 라이브러리 전송 후 새로 시작합니다.

<details>
<summary>분기 그래프</summary>

<a href="../../images/studio/workshop-graph.png"><img src="../../images/studio/workshop-graph.png" alt="분기 그래프" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

새로 승객을 따라가면 영수증이 없습니다. 불러와 직원을 깨우면 보이고 선실로 갑니다. 첫 길을 다시 가서 상태가 남는지 봅니다.

### 어긋날 때

옛 조건이면 버전과 시작점을, 양쪽에 영수증이 있으면 단서 지급 노드를 봅니다.

### 한 걸음 더

재방문하면 벽시계가 5분 빠른 걸 알게 해 봅니다.

**[남길 기록](README.md#sheet)**　그림 번호와 버전 / 장 또는 장면 / 전후 상태 / 독자나 플레이 반응

## 연관 실험

- [13 “알아”를 세 가지 표정으로](13-expressions.md)
- [33 길 잃은 달을 안내하는 인터랙티브 그림책](33-picture-book.md)

---

[← 이전](31-illustrated.md) · [작업공간 연계 창작](README.md#g7) · [창작 실험실](README.md) · [다음 →](33-picture-book.md)
