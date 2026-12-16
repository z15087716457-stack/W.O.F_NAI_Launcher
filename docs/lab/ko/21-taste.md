[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](../../guide/ko/README.md)　/　[창작 실험실](README.md)

<p align="center"><a href="../zh-CN/21-taste.md">简体中文</a> · <a href="../zh-TW/21-taste.md">繁體中文</a> · <a href="../en/21-taste.md">English</a> · <a href="../ja/21-taste.md">日本語</a> · <strong>한국어</strong></p>

# 21 · 작가 이름을 가리고 취향 기록하기

공개 예시 세 장으로 색을 읽은 뒤 내 즐겨찾기와 탈락작을 비교합니다.

**조작 안내**　[로컬 갤러리와 설정 재사용](../../guide/ko/gallery.md) · [로컬 의미 검색과 유사 이미지 찾기](../../guide/ko/rag.md) · [무한 캔버스와 기록](../../guide/ko/canvas.md)

## 준비

각 그림을 3초만 보고 첫 시선, 인물 크기, 가장 밝은 곳을 적습니다. 벽에 걸 그림과 다음 작업에 빌릴 그림을 따로 고릅니다.

### 공개 작품 관찰

<table>
  <tr>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c01.jpg"><img src="../../../assets/images/explore-example-c01.jpg" alt="연녹색 유적과 작은 인물" width="100%"></a><br><sub>A · 연녹색 유적과 작은 인물</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c04.jpg"><img src="../../../assets/images/explore-example-c04.jpg" alt="남색 물가와 흰옷" width="100%"></a><br><sub>B · 남색 물가와 흰옷</sub></td>
    <td width="33%" valign="top"><a href="../../../assets/images/explore-example-c12.jpg"><img src="../../../assets/images/explore-example-c12.jpg" alt="분홍 배경과 원근" width="100%"></a><br><sub>C · 분홍 배경과 원근</sub></td>
  </tr>
</table>

저장소의 화풍 탐색 예시입니다. 소재와 구도가 다르므로 관찰에 쓰고 태그나 참조 강도의 효과는 따로 검증합니다.

<details>
<summary>관찰 후 열어 픽셀 비율 계산하기</summary>

A, B, C에서 RGB 모두 200 이상인 픽셀은 12.6%, 1.3%, 12.5%입니다. 최대와 최소 채널 차가 96 이상은 0.8%, 22.1%, 68.1%입니다. 연습용 기준이며 아름다움이나 체감 밝기를 뜻하지 않습니다.

저장소 루트에서 Pillow가 설치된 Python으로 실행합니다. 번호, 밝은 비율, 채널 차가 큰 비율 순으로 퍼센트를 표시합니다.

~~~python
from PIL import Image

for number in ('01', '04', '12'):
    with Image.open(f'assets/images/explore-example-c{number}.jpg') as src:
        rgb = src.convert('RGB')
        pixels = list(rgb.get_flattened_data() if hasattr(rgb, 'get_flattened_data') else rgb.getdata())
    light = sum(min(p) >= 200 for p in pixels)
    spread = sum(max(p) - min(p) >= 96 for p in pixels)
    print(number, round(100 * light / len(pixels), 1), round(100 * spread / len(pixels), 1))
~~~

</details>

## 실습과 비교

**1.** A는 사면에 비해 작은 사람, B는 짙푸른 바다와 흰옷, C는 분홍을 가르는 가까운 다리입니다. 인물을 가리고 다시 투표해 봅니다.

**2.** 측정란에서 A와 C는 밝은 픽셀 비율은 비슷하지만 채널 차이는 큽니다. 밝다는 말을 넓은 옅은 면, 어둠 속 빛, 강렬한 배색으로 나눕니다.

**3.** 비슷한 시기와 소재의 즐겨찾기 여섯 장과 미등록 여섯 장을 짝짓습니다. 설정을 가리고 고른 뒤 이유를 쓰고 마지막에 태그와 특징 빈도를 비교합니다.

<details>
<summary>로컬 갤러리와 이미지 정보</summary>

<a href="../../images/readme/en/gallery.webp"><img src="../../images/readme/en/gallery.webp" alt="로컬 갤러리와 이미지 정보" width="100%"></a>

<sub>3.0 실제 화면에 예시 작가명, 프롬프트, 잔액과 대화를 사용했습니다.</sub>

</details>

### 실험 노트 예시

전시는 A, 연습은 C라면 공간은 감상용, 동작은 연구용입니다. A의 유적에 C의 낮은 시점을 넣어 기세가 남는지 봅니다.

### 어긋날 때

별을 잊었을 수도 있습니다. 애매한 쌍을 보류하고 다른 소재로 다시 확인합니다.

### 한 걸음 더

‘인물이 없어도 남색 위 작은 흰빛을 고른다’처럼 예측을 쓰고 반례 한 장을 남깁니다.

**[남길 기록](README.md#sheet)**　출처와 선별 조건 / 선정 이유 / 반례 / 컬렉션이나 다음 과제

## 연관 실험

- [23 가장 많이 그린 게 가장 좋아하는 걸까](23-habits.md)
- [27 화풍 연구원과 부드러운 빛의 출처 찾기](27-researcher.md)

---

[← 이전](20-pixel.md) · [갤러리와 취향](README.md#g5) · [창작 실험실](README.md) · [다음 →](22-salvage.md)
