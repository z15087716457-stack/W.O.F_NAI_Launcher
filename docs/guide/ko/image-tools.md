[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/image-tools.md">简体中文</a> · <a href="../zh-TW/image-tools.md">繁體中文</a> · <a href="../en/image-tools.md">English</a> · <a href="../ja/image-tools.md">日本語</a> · <strong>한국어</strong></p>

# 부분 다시 그리기, 감독 도구와 확대

소매만 수정하려면 원본을 보관하고 마스크를 사용합니다. 선화 추출과 배경 제거는 감독 도구로 처리하고 마지막에 확대합니다.

## 부분 수정과 화면 확장

**1.** 원본을 부분 수정 편집기로 엽니다. 소매를 확대해 주변 천까지 조금 칠하고 손가락과 배경에 묻은 마스크는 지웁니다. 넓은 부분은 올가미나 마술봉을 씁니다.

**2.** `yellow raincoat, folded cuff`를 추가합니다. 원본, 마스크, 강도와 비용을 확인한 뒤 적용하고 생성합니다. 스페이스로 OLD를 보면서 경계, 그림자와 손가락을 비교합니다.

**3.** 가로로 늘리려면 폭을 키우고 빈 곳과 기존 그림의 경계를 조금 겹쳐 마스킹합니다. 이어질 배경을 설명합니다. 이음새가 보이면 원본에서 마스크를 조정합니다.

<a href="../../../docs/images/readme/en/tools-inpaint.webp"><img src="../../../docs/images/readme/en/tools-inpaint.webp" alt="부분 수정 편집기" width="100%"></a>

## 감독 도구와 로컬 처리

선화를 만들 때는 잡선을 정리하고 선을 뽑아 채색합니다. 배경을 제거하면 체크무늬 위에서 머리카락 끝을 확인합니다. 스케치와 표정 수정도 있습니다. 클라우드 비용은 먼저 확인합니다. 픽셀 아트는 로컬 Pixel Snap으로 정렬합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/tools-director.webp"><img src="../../../docs/images/readme/en/tools-director.webp" alt="감독 도구" width="100%"></a><br><sub>감독 도구</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/tools-upscale.webp"><img src="../../../docs/images/readme/en/tools-upscale.webp" alt="확대 옵션" width="100%"></a><br><sub>확대 옵션</sub></td>
  </tr>
</table>

## 확대 방식 선택

- **NovelAI**　클라우드 2배 확대는 입력 크기 제한과 요금을 확인합니다. 큰 원본에는 로컬 방식을 시도합니다.

- **Real-ESRGAN**　내장 애니 모델로 2배부터 시험하고 투명 경계를 확인합니다. 로컬 확대는 Anlas를 쓰지 않으며 속도는 기기에 따라 다릅니다.

- **Windows 고급 옵션**　로컬 확대 설정에서 GPU 지원을 봅니다. 호환 NVIDIA 환경은 RTX Video나 SeedVR2를 쓸 수 있습니다. 후자는 별도 모델과 VRAM이 필요하므로 디스크 여유를 보고 한 장부터 시험합니다.

## 대화용 표정 세트 만들기

놀람, 망설임, 안도 모두 같은 무표정 원본에서 시작합니다. 직전 결과를 반복 수정하면 얼굴이 달라질 수 있습니다. 대사 순서로 게임 표시 크기에 맞춰 보고 구분이 안 되면 눈썹과 입꼬리부터 조절합니다.

## 짧은 실습

손에 든 유리잔은 테두리만 덮는 안과 주변을 조금 포함한 안을 준비합니다. OLD로 손가락과 반사선을 확인하고 하나를 제출합니다. 투명 출력은 밝고 어두운 바탕에서 봅니다.

[창작 실험실](../../lab/ko/README.md) · [18 스케치](../../lab/ko/18-sketch.md) · [19 투명 소재](../../lab/ko/19-alpha.md)

**다음으로**　[이미지 기반 생성, Vibe와 정밀 참조](references.md) · [무한 캔버스와 기록](canvas.md) · [비용, 백업과 문제 해결](faq.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
