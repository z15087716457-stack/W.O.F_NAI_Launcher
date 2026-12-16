[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)

<p align="center"><a href="../zh-CN/nai-agent.md">简体中文</a> · <a href="../zh-TW/nai-agent.md">繁體中文</a> · <a href="../en/nai-agent.md">English</a> · <a href="../ja/nai-agent.md">日本語</a> · <strong>한국어</strong></p>

# 이미지 도우미 NAI Agent

NAI Agent는 생성 화면의 이미지 도우미입니다. 3.0에는 Pi 1.9.0이 들어 있습니다. 읽기 전용으로 분석한 다음 수정안을 검토합니다.

## 모델 연결과 권한 설정

**1.** 모델 설정에서 도구 호출을 지원하는 모델을 추가합니다. 이미지를 분석하려면 시각 입력도 지원해야 합니다. 모델 서비스와 NovelAI 이미지 계정은 설정과 요금이 별도입니다.

**2.** 생성 또는 화풍 탐색에서 NAI Agent를 열고 하단에서 모델과 읽기 전용을 선택합니다. 이미지를 끌어 놓거나 @로 첨부한 뒤 조명에 영향을 주는 세 단어만 분석해 달라고 합니다.

<a href="../../../docs/images/readme/en/gen-agent.webp"><img src="../../../docs/images/readme/en/gen-agent.webp" alt="캔버스 옆 이미지 도우미" width="100%"></a>

## 변경 사항을 먼저 검토

> 인물, 작가 태그와 구도는 유지하고 새벽, 정오, 저녁 조명을 프롬프트 세트 카드에 정리해 줘. 아직 생성하지 마.

**1.** 묻기 모드에서 위 요청을 보냅니다. 인물, 제외어와 조명을 보고 하나를 불러옵니다. 모델과 참조는 바뀌지 않으므로 별도로 확인합니다.

**2.** 긴 문장은 인물, 배경, 조명 임시 블록으로 나눠 달라고 합니다. 차이 카드에서 삭제, 가중치와 인물 배정을 확인합니다. 조언만 들을 때는 읽기 전용으로 돌아갑니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-promptset.webp"><img src="../../../docs/images/readme/en/agent-card-promptset.webp" alt="프롬프트 세트" width="100%"></a><br><sub>프롬프트 세트</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-diff.webp"><img src="../../../docs/images/readme/en/agent-card-diff.webp" alt="프롬프트 차이" width="100%"></a><br><sub>프롬프트 차이</sub></td>
  </tr>
</table>

가져오기는 프롬프트를 편집기에 보냅니다. 장면의 생성 버튼은 그 장면 한 장을 요청합니다. 한 항목만 수정하도록 요청하고 버전 표시를 확인합니다. 카드 메뉴에서 순서 블록으로 저장해 다시 쓸 수 있습니다.

## 비용과 도구 범위 확인

자동은 일반 작업 공간 변경을 허용하며 전체 권한은 파일과 명령 실행도 허용합니다. 생성과 클라우드 이미지 작업마다 가격 카드에서 동작, 장수, 잔액, 예상치를 확인합니다. 0으로 표시돼도 승인이 필요합니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-gate.webp"><img src="../../../docs/images/readme/en/agent-card-gate.webp" alt="작업 확인" width="100%"></a><br><sub>작업 확인</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-images.webp"><img src="../../../docs/images/readme/en/agent-card-images.webp" alt="생성 결과" width="100%"></a><br><sub>생성 결과</sub></td>
  </tr>
</table>

/로 명령과 스킬을 보고 긴 대화는 `/compact`로 줄입니다. 설정에서 MCP 도구를 추가할 수 있습니다. 외부 에이전트나 Krita를 쓰면 브리지 권한을 확인합니다. 외부에서 초안을 준비하고 실제 생성은 Studio에서 시작합니다.

## 검증할 수 있는 피드백 요청

> 두 그림을 비교해 눈에 보이는 차이, 가능한 원인과 취향을 나눠 줘. 재생성 없이 할 수 있는 방법부터 각각 검증 가능한 세 가지를 알려 줘.

먼저 자르기와 중립 배경을 시험한 뒤 필요한 부분만 다시 그립니다. 검토 순서는 개인 Skill로 남길 수 있습니다.

<table>
  <tr>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-ask.webp"><img src="../../../docs/images/readme/en/agent-card-ask.webp" alt="도우미 질문" width="100%"></a><br><sub>도우미 질문</sub></td>
    <td width="50%" valign="top"><a href="../../../docs/images/readme/en/agent-card-settings.webp"><img src="../../../docs/images/readme/en/agent-card-settings.webp" alt="설정 변경 검토" width="100%"></a><br><sub>설정 변경 검토</sub></td>
  </tr>
</table>

## 짧은 실습

인물과 파란 우산을 지키며 역을 더 비어 보이게 할 두 방법과 삭제할 말, 사라질 세부를 읽기 전용으로 묻습니다. 한 안만 차이로 보고 인물 변경이 있으면 범위를 줄입니다.

[창작 실험실](../../lab/ko/README.md) · [26 미술 감독](../../lab/ko/26-direction.md) · [29 콘티](../../lab/ko/29-storyboard.md)

**다음으로**　[프롬프트 블록](blocks.md) · [로컬 의미 검색과 유사 이미지 찾기](rag.md) · [비용, 백업과 문제 해결](faq.md)

---

[프로젝트 홈](../../../README.ko.md)　/　[튜토리얼 목차](README.md)
