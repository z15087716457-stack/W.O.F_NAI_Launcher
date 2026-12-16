[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/14-distance.md">简体中文</a> · <a href="../zh-TW/14-distance.md">繁體中文</a> · <a href="../en/14-distance.md">English</a> · <a href="../ja/14-distance.md">日本語</a> · <strong>한국어</strong></p>

# 14 · 우산 하나로 그리는 두 사람의 거리

위치는 고정하고 우산 손잡이와 어깨, 발끝으로 다툼 전후를 표현합니다.

**조작 안내**　[생성 설정과 다인 구도](../../guide/ko/generation.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md) · [이미지 도우미 NAI Agent](../../guide/ko/nai-agent.md)

## 준비

다인 모델에서 첫 줄은 공통, 둘째는 왼쪽, 셋째는 오른쪽에 넣습니다. 머리색과 코트 길이를 다르게 하고 한 사람만 우산을 듭니다.

### 프롬프트 재료

~~~text
two adults, rainy sidewalk, side view, full body, single umbrella
short black hair, long coat, holding umbrella, looking ahead
white hair, short jacket, walking beside another person, looking down
~~~

## 실습과 비교

**1.** 위치점을 살짝 벌려 누가 들었는지, 마른 쪽과 소매 색을 확인합니다. 나중에 상대를 붙잡을 빈손도 적습니다.

**2.** 오른쪽이 돌아서도 왼쪽은 상대에게 우산을 기울입니다. 방향을 복구하고 가까이 둡니다. 동작과 간격은 따로 시험합니다.

**3.** 얼굴을 가리고 누가 누구를 배려하는지 근거를 찾아봅니다. 맞잡은 손보다 한쪽 젖은 어깨가 더 잘 말해 줄 수 있습니다.

<details>
<summary>도우미의 인물 위치 미리보기</summary>

<a href="../../images/readme/en/agent-card-position.webp"><img src="../../images/readme/en/agent-card-position.webp" alt="도우미의 인물 위치 미리보기" width="460"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

실루엣에서 우산 기울기만 배려를 보여 준다면 다음 컷은 젖은 소매로 답을 줍니다.

### 어긋날 때

우산이 늘면 양쪽 소지품을 봅니다. 손가락이 엉키면 소매를 잡게 합니다.

### 한 걸음 더

몇 년 뒤 같은 구도에서 우산을 든 사람을 바꿔 보답을 그립니다.

**[남길 기록](README.md#sheet)**　인물과 참조 버전 / 특징 / 의도한 변경 / 가림과 충돌 / 최소 수정

## 연관 실험

- [08 카메라로 말하기, 막차는 왔을까?](08-camera.md)
- [30 연속성 점검, 편지는 언제 젖었나](30-script-check.md)

---

[← 이전](13-expressions.md) · [캐릭터 디자인](README.md#g3) · [창작 실험실](README.md) · [다음 →](15-continuity.md)
