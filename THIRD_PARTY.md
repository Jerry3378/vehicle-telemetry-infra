# 서드파티 구성요소

사용한 오픈소스와 외부 자료의 이름, 버전, 라이선스, 출처입니다. 출처 미표기·라이선스 위반 시 5점 감점이므로 사용할 때마다 추가합니다.
GPL·AGPL처럼 조건이 있는 라이선스는 "사용 조건 확인" 칸에 어떻게 지켰는지 적습니다.

## 인프라·도구
| 이름 | 버전 | 라이선스 | 출처 | 용도 | 사용 조건 확인 |
|---|---|---|---|---|---|
| Terraform | (예: 1.9.x) | BUSL-1.1 | https://github.com/hashicorp/terraform | IaC | 교육용 사용, 경쟁 상용 서비스 아님 |
| Terraform CloudStack Provider | 0.7.0 | Apache-2.0 | https://github.com/apache/cloudstack-terraform-provider | provider | |
| TFLint | 0.54.0 | MPL-2.0 | https://github.com/terraform-linters/tflint | 정적 분석 | |
| Checkov | 3.x | Apache-2.0 | https://github.com/bridgecrewio/checkov | 정적 분석, 사용자 정의 정책 | |
| Conftest | 0.56.0 | Apache-2.0 | https://github.com/open-policy-agent/conftest | Policy as Code | |

## 애플리케이션
| 이름 | 버전 | 라이선스 | 출처 | 용도 | 사용 조건 확인 |
|---|---|---|---|---|---|
| Eclipse Mosquitto | 2.0.20 (컨테이너) | EPL-2.0 / EDL-1.0 | https://github.com/eclipse/mosquitto | MQTT 브로커 | 수정 없이 컨테이너로 실행 |
| PostgreSQL | 16.6 (컨테이너) | PostgreSQL License | https://www.postgresql.org | DB (주·복제) | |
| Docker Engine / Compose | | Apache-2.0 | https://github.com/moby/moby, https://github.com/docker/compose | 컨테이너 실행 | |
| Ubuntu 이미지 | 22.04 | 여러 라이선스 | Solid Cloud 제공 템플릿 | VM OS | |
| Python | 3.12 (python:3.12-slim) | PSF | https://www.python.org | 수집기·시뮬레이터 런타임 | |
| Eclipse Paho MQTT Python | 2.1.0 | EPL-2.0 / EDL-1.0 | https://github.com/eclipse/paho.mqtt.python | MQTT 클라이언트 | 수정 없이 라이브러리로 사용 |
| psycopg / psycopg-pool | 3.2.3 / 3.2.4 | LGPL-3.0 | https://github.com/psycopg/psycopg | PostgreSQL 드라이버 | 수정 없이 동적 링크(pip 설치)로 사용 |
| prometheus-client (Python) | 0.21.1 | Apache-2.0 | https://github.com/prometheus/client_python | 지표 노출 | |
| Alpine Linux 이미지 | 3.20 | 여러 라이선스 | https://alpinelinux.org | S4 모의 수신기(nc) | |

## 부하 테스트·모니터링
| 이름 | 버전 | 라이선스 | 출처 | 용도 | 사용 조건 확인 |
|---|---|---|---|---|---|
| Prometheus | 2.55.1 | Apache-2.0 | https://github.com/prometheus/prometheus | 지표 수집 | |
| node_exporter | 1.8.2 | Apache-2.0 | https://github.com/prometheus/node_exporter | VM 지표 | |
| postgres_exporter | 0.16.0 | Apache-2.0 | https://github.com/prometheus-community/postgres_exporter | DB 지표 | |
| Grafana | 11.3.1 | AGPL-3.0 | https://github.com/grafana/grafana | 대시보드 | 수정·재배포 없이 내부용으로만 실행 |
| k6 | 0.54.0 | AGPL-3.0 | https://github.com/grafana/k6 | 부하 테스트 | 수정·배포하지 않고 도구로만 실행 |

## 참고한 자료 (코드를 가져오지 않은 아이디어 참고)
- Apache CloudStack 문서 (VPC, Network ACL, 로드 밸런서 규칙)
- Terraform CloudStack provider 0.7.0 스키마와 소스 (속성 확인용)
- Mosquitto, PostgreSQL(pg_basebackup, target_session_attrs) 공식 문서
- 테스트 데이터: 차량 데이터는 모두 시뮬레이터가 만든 가짜 값(좌표는 임의 생성), 실제 개인정보 없음
