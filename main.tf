data "aws_caller_identity" "current" {
  provider = aws.project
}

locals {
  # Generar nombres de colas de forma más simple
  queue_names = {
    for k, v in var.sqs_config : k => {
      standard_name = "${var.client}-${var.functionality}-${var.environment}-${v["dead_letter_queue"] ? "dlq" : "sqs"}-${k}"
      fifo_name     = "${var.client}-${var.functionality}-${var.environment}-${v["dead_letter_queue"] ? "dlq" : "sqs"}-${k}.fifo"
      final_name    = v["fifo_queue"] ? "${var.client}-${var.functionality}-${var.environment}-${v["dead_letter_queue"] ? "dlq" : "sqs"}-${k}.fifo" : "${var.client}-${var.functionality}-${var.environment}-${v["dead_letter_queue"] ? "dlq" : "sqs"}-${k}"
    }
  }

  # Los filtros usan el operador condicional (y no && / ||) para proteger el acceso a redrive_policy:
  # antes de Terraform 1.12 los operadores lógicos no cortocircuitan y fallarían con redrive_policy = null.

  # Colas con redrive_policy SIN destino externo: el módulo crea su propia DLQ
  queues_with_dlq = {
    for k, v in var.sqs_config : k => v
    if v.redrive_policy == null ? false : (v.redrive_policy.dead_letter_target_arn == null && v.redrive_policy.dead_letter_target_key == null)
  }

  # Colas con redrive_policy hacia un destino existente (ARN externo o clave de otra cola del mapa)
  queues_with_external_redrive = {
    for k, v in var.sqs_config : k => v
    if v.redrive_policy == null ? false : (v.redrive_policy.dead_letter_target_arn != null || v.redrive_policy.dead_letter_target_key != null)
  }

  # Redrive en línea de aws_sqs_queue: solo con la DLQ propia del módulo. null (atributo sin gestionar)
  # para el resto, en particular para las colas con destino externo, que se gestionan en
  # aws_sqs_queue_redrive_policy.external (evita la doble gestión del mismo atributo).
  inline_redrive_policy = {
    for k, v in var.sqs_config : k => contains(keys(local.queues_with_dlq), k) ? jsonencode({
      deadLetterTargetArn = aws_sqs_queue.dlq[k].arn
      maxReceiveCount     = v.redrive_policy.max_receive_count
    }) : null
  }

  # Generar nombres de DLQ
  dlq_names = {
    for k, v in local.queues_with_dlq : k => {
      final_name = v["fifo_queue"] ? "${var.client}-${var.functionality}-${var.environment}-dlq-${k}.fifo" : "${var.client}-${var.functionality}-${var.environment}-dlq-${k}"
    }
  }
}

###########################################
############ Dead Letter Queues ###########
###########################################

resource "aws_sqs_queue" "dlq" {
  provider = aws.project
  for_each = local.queues_with_dlq

  name = local.dlq_names[each.key].final_name

  # Configuración de retención extendida para inspección de mensajes fallidos
  message_retention_seconds = each.value.redrive_policy.dlq_message_retention_seconds
  fifo_queue                = each.value["fifo_queue"]

  # Seguridad en reposo - Usar la misma KMS key que la cola principal
  sqs_managed_sse_enabled = each.value["kms_master_key_id"] == "" ? true : null
  kms_master_key_id       = each.value["kms_master_key_id"] != "" ? each.value["kms_master_key_id"] : null

  tags = merge(
    {
      Name = local.dlq_names[each.key].final_name
    },
    each.value["additional_tags"]
  )
}

# Política de acceso para las DLQ (permite al propietario de la cuenta acceso completo)
resource "aws_sqs_queue_policy" "dlq_policy" {
  provider  = aws.project
  for_each  = local.queues_with_dlq
  queue_url = aws_sqs_queue.dlq[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "__owner_statement"
        Effect    = "Allow"
        Principal = { AWS = data.aws_caller_identity.current.account_id }
        Action    = "SQS:*"
        Resource  = aws_sqs_queue.dlq[each.key].arn
      }
    ]
  })
}

###########################################
############ Main SQS Queues ##############
###########################################

resource "aws_sqs_queue" "sqs" {
  provider = aws.project
  for_each = var.sqs_config

  # Usar el nombre generado en locals
  name = local.queue_names[each.key].final_name

  # Configuración de la cola
  delay_seconds              = each.value["delay_seconds"]
  max_message_size           = each.value["max_message_size"]
  message_retention_seconds  = each.value["message_retention_seconds"]
  receive_wait_time_seconds  = each.value["receive_wait_time_seconds"]
  visibility_timeout_seconds = each.value["visibility_timeout_seconds"]
  fifo_queue                 = each.value["fifo_queue"]

  # Seguridad en reposo - Cifrado
  sqs_managed_sse_enabled = each.value["kms_master_key_id"] == "" ? true : null
  kms_master_key_id       = each.value["kms_master_key_id"] != "" ? each.value["kms_master_key_id"] : null

  # Redrive Policy — redirige mensajes fallidos a la DLQ creada por el módulo.
  # Si la cola usa un destino externo, se configura en aws_sqs_queue_redrive_policy.external
  redrive_policy = local.inline_redrive_policy[each.key]

  # Etiquetas - Solo Name y etiquetas adicionales específicas para este recurso
  tags = merge(
    {
      Name = local.queue_names[each.key].final_name
    },
    each.value["additional_tags"]
  )
}

###########################################
######## Redrive hacia cola existente #####
###########################################

# Se usa un recurso aparte (y no el atributo en línea) porque una cola del mapa no puede
# referenciar el ARN de otra instancia de aws_sqs_queue.sqs sin crear un ciclo.
resource "aws_sqs_queue_redrive_policy" "external" {
  provider  = aws.project
  for_each  = local.queues_with_external_redrive
  queue_url = aws_sqs_queue.sqs[each.key].id

  redrive_policy = jsonencode({
    deadLetterTargetArn = each.value.redrive_policy.dead_letter_target_arn != null ? each.value.redrive_policy.dead_letter_target_arn : aws_sqs_queue.sqs[each.value.redrive_policy.dead_letter_target_key].arn
    maxReceiveCount     = each.value.redrive_policy.max_receive_count
  })
}

# Configuración de políticas de acceso para las colas SQS
resource "aws_sqs_queue_policy" "sqs_policy" {
  provider  = aws.project
  for_each  = var.sqs_config
  queue_url = aws_sqs_queue.sqs[each.key].id
  policy    = data.aws_iam_policy_document.combined[each.key].json
}

# Política base que permite acceso completo al propietario de la cuenta
data "aws_iam_policy_document" "root_policy" {
  provider = aws.project
  for_each = var.sqs_config

  statement {
    sid     = "__owner_statement"
    actions = ["SQS:*"]
    # ARN de la propia cola: evita data.aws_region.current.name, deprecado en el provider 6.x.
    resources = [aws_sqs_queue.sqs[each.key].arn]
    effect    = "Allow"
    principals {
      type        = "AWS"
      identifiers = [data.aws_caller_identity.current.account_id]
    }
  }
}

# Políticas dinámicas definidas por el usuario
data "aws_iam_policy_document" "dynamic_policy" {
  provider = aws.project
  for_each = var.sqs_config

  dynamic "statement" {
    for_each = each.value["statements"]
    content {
      sid       = statement.value["sid"]
      actions   = statement.value["actions"]
      resources = statement.value["resources"]
      effect    = statement.value["effect"]
      principals {
        type        = statement.value["type"]
        identifiers = statement.value["identifiers"]
      }

      dynamic "condition" {
        for_each = statement.value["condition"]
        content {
          test     = condition.value["test"]
          variable = condition.value["variable"]
          values   = condition.value["values"]
        }
      }
    }
  }
}

# Combinación de políticas base y dinámicas
data "aws_iam_policy_document" "combined" {
  provider = aws.project
  for_each = var.sqs_config

  override_policy_documents = [
    data.aws_iam_policy_document.root_policy[each.key].json,
    data.aws_iam_policy_document.dynamic_policy[each.key].json
  ]
}

###########################################
############ Lambda Triggers ##############
###########################################

locals {
  # Filtrar solo las colas que tienen lambda_trigger configurado y habilitado.
  # enabled = false NO crea el mapping; para crearlo deshabilitado usar paused = true.
  lambda_triggers = {
    for k, v in var.sqs_config : k => v.lambda_trigger
    if v.lambda_trigger == null ? false : v.lambda_trigger.enabled
  }
}

resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  provider = aws.project
  for_each = local.lambda_triggers

  event_source_arn                   = aws_sqs_queue.sqs[each.key].arn
  function_name                      = each.value.function_arn
  batch_size                         = each.value.batch_size
  maximum_batching_window_in_seconds = each.value.maximum_batching_window_in_seconds

  dynamic "scaling_config" {
    for_each = each.value.maximum_concurrency != null ? [each.value.maximum_concurrency] : []
    content {
      maximum_concurrency = scaling_config.value
    }
  }

  function_response_types = length(each.value.function_response_types) > 0 ? each.value.function_response_types : null

  dynamic "filter_criteria" {
    for_each = length(each.value.filter_criteria) > 0 ? [true] : []
    content {
      dynamic "filter" {
        for_each = each.value.filter_criteria
        content {
          pattern = filter.value.pattern
        }
      }
    }
  }

  # paused = true mantiene el mapping pero deshabilitado (default false => enabled = true)
  enabled = !each.value.paused
}
