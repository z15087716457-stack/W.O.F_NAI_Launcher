[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/references.md">简体中文</a> · <a href="../zh-TW/references.md">繁體中文</a> · <a href="../en/references.md">English</a> · <a href="../ja/references.md">日本語</a> · <strong>한국어</strong></p>

# 이미지 기반 생성, Vibe와 정밀 참조

생성 창에 이미지를 끌어 놓고 무엇을 유지할지 고릅니다. 프롬프트와 설정만 필요하면 생성 정보를 읽습니다.

## 목적에 맞는 모드 선택

- **이미지 기반 생성**　스케치나 사진을 밑그림으로 넣고 원하는 장면을 적습니다. 강도를 조금씩 올립니다. 높을수록 원래 윤곽이 달라질 수 있습니다.

**모델 지원**　V4는 Vibe, V4.5는 Vibe 또는 정밀 참조를 지원합니다. V5는 의상을 포함한 정밀 참조를 지원하며 Vibe는 사용할 수 없습니다.

- **Vibe**　색과 붓질을 참고할 이미지를 고르고 현재 모델의 인코딩 상태를 확인합니다. 정보 추출량과 강도를 조정합니다. 처음에는 인코딩 비용이 들 수 있어 결과를 저장해 둡니다.

- **정밀 참조**　V4.5는 인물, 스타일 또는 둘 다 선택합니다. V5는 의상을 따로 지정하거나 인물과 함께 참조할 수 있습니다. 각 이미지 유형과 활성 상태를 확인합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/refs-vibe.webp"><img src="../../../docs/images/readme/en/refs-vibe.webp" alt="Vibe 라이브러리" width="100%"></a><br><sub>Vibe 라이브러리</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/refs-precise.webp"><img src="../../../docs/images/readme/en/refs-precise.webp" alt="정밀 참조 유형과 강도" width="100%"></a><br><sub>정밀 참조 유형과 강도</sub></td>
  </tr>
</table>

## 예시　비옷으로 갈아입히기

**1.** V5를 선택합니다. 첫 참조를 인물로 설정하고 의상 동시 참조를 끕니다. 두 번째 비옷 자료는 의상으로 지정합니다.

**2.** 동작과 배경을 적고 기존 옷과 충돌하는 말을 지웁니다. 한 장으로 얼굴과 옷깃을 확인한 뒤 의상 참조 강도만 바꿔 비교합니다.

## 참조가 적용되지 않을 때

정밀 참조가 Vibe보다 우선합니다. V5 부분 수정 중에는 정밀 참조가 중지됩니다. 활성 참조에 따라 Turbo에서 Full로 바뀔 수 있습니다. 모드, 일시 중지 표시, 적용 중인 입력과 예상 비용을 확인합니다.

## 어떤 참조가 강한지 구분하기

모델, 문구와 시드를 고정하고 참조 없음, 인물만, 의상만, 둘 다를 비교합니다. 얼굴, 머리, 옷깃, 소매를 따로 봅니다. 함께 쓸 때만 어긋나면 인물 쪽 의상 설정부터 확인합니다. 자세가 강하게 따라오면 단순한 배경의 중립 자세로 바꿉니다.

**다음으로**　[부분 다시 그리기, 감독 도구와 확대](image-tools.md) · [생성 설정과 다인 구도](generation.md) · [로컬 갤러리와 설정 재사용](gallery.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
