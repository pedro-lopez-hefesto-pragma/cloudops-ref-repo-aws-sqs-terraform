# Changelog

Todas las versiones notables de este módulo se documentan en este archivo.
El formato sigue [Keep a Changelog](https://keepachangelog.com/) y el módulo
usa [Semantic Versioning](https://semver.org/).

## [1.1.0] - 2026-12-04

### Added
- **`lambda_trigger.paused`** (`bool`, default `false`): crea (o mantiene) el
  `aws_lambda_event_source_mapping` deshabilitado en AWS (`enabled = false`)
  sin destruirlo. Permite adoptar un mapping existente que está pausado y
  reactivarlo sin recrearlo.
- **`redrive_policy.dead_letter_target_arn`** y
  **`redrive_policy.dead_letter_target_key`** (`string`, default `null`):
  apuntan el redrive a una cola existente (ARN externo) u otra cola del mismo
  `sqs_config` (clave). Con cualquiera de los dos el módulo no crea su DLQ
  propia para esa cola. Se aplican con el nuevo recurso
  `aws_sqs_queue_redrive_policy.external`, porque una instancia de
  `aws_sqs_queue.sqs` no puede referenciar a otra del mismo recurso sin ciclo.
- Validaciones para los campos nuevos: solo uno de ARN o clave, la clave debe
  existir en `sqs_config` y ser distinta de la propia cola, y ninguno de los dos
  puede ser una cadena vacía.
- `dead_letter_target_arn` debe ser conocido en el plan (ver README).
- Pruebas con `terraform test` y `mock_provider` en `tests/` (retrocompatibilidad
  y funcionalidad nueva).

### Fixed
- `local.lambda_triggers` usaba `&&` sobre `lambda_trigger` (que puede ser `null`),
  lo que fallaba en Terraform < 1.12 para cualquier cola sin `lambda_trigger`. Se
  reescribe con el operador condicional; el plan resultante es el mismo.

### Compatibilidad
- Retrocompatible: sin los campos nuevos el módulo genera los mismos recursos,
  claves de `for_each`, nombres físicos y atributos que `v1.0.5`.
- `lambda_trigger.enabled` conserva su semántica: `false` sigue sin crear el
  mapping. `paused` solo aplica cuando `enabled = true`.
- Las DLQ creadas por el módulo (`redrive_policy` sin destino externo) siguen
  usando el atributo `redrive_policy` en línea de `aws_sqs_queue`.
- No cambia el comportamiento en ninguna versión de Terraform soportada (1.3+):
  las expresiones nuevas usan el operador condicional en lugar de `&&`/`||`
  sobre valores `null`, que no cortocircuitan antes de Terraform 1.12.
- No cambian `required_version` ni la versión mínima del provider AWS
  (`>= 4.31.0`), que es justo la versión que introdujo
  `aws_sqs_queue_redrive_policy`.
