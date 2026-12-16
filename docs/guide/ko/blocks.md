[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/blocks.md">简体中文</a> · <a href="../zh-TW/blocks.md">繁體中文</a> · <a href="../en/blocks.md">English</a> · <a href="../ja/blocks.md">日本語</a> · <strong>한국어</strong></p>

# 프롬프트 블록

블록은 반복해서 넣을 수 있는 프롬프트 조각입니다. 비 오는 출근길을 주제로 인물은 고정하고 의상은 순서대로, 배경은 무작위로 바꿔 봅니다.

## 블록 세 개 만들기

**1.** `short hair, green eyes`를 선택한 뒤 우클릭해 ‘출근길 인물’ 블록으로 저장합니다. 블록 라이브러리에서 만들어도 됩니다. 삽입한 카드에서 고정을 고르면 매번 모든 항목이 들어갑니다.

**2.** ‘의상’을 만들고 아래 세 줄을 붙여 넣습니다. 쉼표로 나뉘는 단어를 `1::…::`로 묶으면 한 항목이 됩니다. 인물 칸에 넣고 순서를 선택합니다.

~~~text
1::yellow raincoat, rain boots::
1::white sweater, long skirt::
1::school uniform, blue ribbon::
~~~

**3.** `train station`, `bus stop`, `crosswalk`를 별도 항목으로 저장해 배경 블록을 기본 칸에 넣습니다. 무작위, 개수 1, 확률 100%를 선택하고 펼쳐진 내용을 확인합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-sequential.webp"><img src="../../../docs/images/readme/en/blocks-sequential.webp" alt="순서와 다음 항목" width="100%"></a><br><sub>순서와 다음 항목</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-random.webp"><img src="../../../docs/images/readme/en/blocks-random.webp" alt="무작위 추출 설정" width="100%"></a><br><sub>무작위 추출 설정</sub></td>
  </tr>
</table>

## 다음 추출 제어

- 순서 블록은 **요청 단위**로 넘어갑니다. 한 번에 네 장을 만들면 같은 의상을 씁니다. 화살표로 돌아가 마음에 드는 항목을 잠그고 배경을 다시 뽑습니다. 확률을 낮추면 가끔 빠집니다.

- 무작위 블록의 가중치 범위도 지정할 수 있습니다. 추출은 들어갈 항목을, 가중치는 강조 정도를 정합니다. 처음에는 가중치를 고정해 비교합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-locked.webp"><img src="../../../docs/images/readme/en/blocks-locked.webp" alt="선택 항목 고정" width="100%"></a><br><sub>선택 항목 고정</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/blocks-dock.webp"><img src="../../../docs/images/readme/en/blocks-dock.webp" alt="블록 사이드바" width="100%"></a><br><sub>블록 사이드바</sub></td>
  </tr>
</table>

## 원본을 두고 화풍 저장

한 번만 쓰려면 일반 텍스트로 넣습니다. 임시 블록에서 수정한 뒤 원본과 비교하거나 복원할 수 있습니다. 작가 태그, 제외어와 설정을 새 화풍 블록으로 저장하고 예시를 끌어 넣어 표지와 순서를 정합니다.

<a href="../../../docs/images/readme/en/blocks-library.webp"><img src="../../../docs/images/readme/en/blocks-library.webp" alt="미리보기가 있는 블록 보관함" width="100%"></a>

## 기본 인상을 유지하며 무작위성 조절하기

예를 들어 최솟값 0.6, 자주 나오는 값 0.9, 최댓값 1.3을 둡니다. 집중과 발산에서 네 번씩 미리 봅니다. 강한 선을 가끔 원하면 높은 쪽 분산을 넓힙니다. 여러 작가가 동시에 높아지면 소프트 균형을 시험합니다.

<a href="../../../docs/images/readme/en/blocks-rules.webp"><img src="../../../docs/images/readme/en/blocks-rules.webp" alt="가중치 분포와 미리보기" width="100%"></a>

작가를 잠그고 배경만 다시 뽑은 뒤 반대로도 시험합니다. 두 결과에 고정한 것과 무작위로 둔 것을 메모해 저장합니다.

## 짧은 실습

낮과 자정은 시간 블록에, 켜진 가로등과 꺼진 간판은 한 후보로 묶습니다. 여러 번 미리 보며 충돌을 찾고 잘 맞은 추첨의 실제 펼친 문구를 남깁니다.

[창작 실험실](../../lab/ko/README.md) · [06 세계 추첨](../../lab/ko/06-world-draw.md) · [07 희귀 사건](../../lab/ko/07-chance.md)

**다음으로**　[화풍 탐색과 선발](style-explore.md) · [프롬프트 번역](translation.md) · [이미지 도우미 NAI Agent](nai-agent.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
