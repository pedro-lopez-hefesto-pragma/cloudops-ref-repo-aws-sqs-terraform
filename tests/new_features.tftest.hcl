# Funcionalidad nueva (v1.1.0): trigger pausado y redrive hacia una cola existente.
# Sin credenciales ni acceso a AWS: terraform init -backend=false && terraform test

mock_provider "aws" {
  alias = "project"

  # El mock genera strings aleatorios; las politicas deben ser JSON valido
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

variables {
  client        = "pragma"
  functionality = "app"
  environment   = "dev"
}

run "trigger_pausado" {
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        lambda_trigger = {
          enabled      = true
          function_arn = "arn:aws:lambda:us-east-1:123456789012:function:worker"
          paused       = true
        }
      }
    }
  }

  assert {
    condition     = keys(aws_lambda_event_source_mapping.sqs_trigger) == ["orders"]
    error_message = "paused = true debe mantener el mapping"
  }
  assert {
    condition     = aws_lambda_event_source_mapping.sqs_trigger["orders"].enabled == false
    error_message = "El mapping debe quedar deshabilitado"
  }
}

run "enabled_false_manda_sobre_paused" {
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        lambda_trigger = {
          enabled      = false
          function_arn = "arn:aws:lambda:us-east-1:123456789012:function:worker"
          paused       = true
        }
      }
    }
  }

  assert {
    condition     = length(aws_lambda_event_source_mapping.sqs_trigger) == 0
    error_message = "enabled = false no crea el mapping aunque paused sea true"
  }
}

run "redrive_por_clave" {
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 7
          dead_letter_target_key = "orders-failed"
        }
      }
      orders-failed = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
      }
    }
  }

  assert {
    condition     = length(aws_sqs_queue.dlq) == 0 && length(aws_sqs_queue_policy.dlq_policy) == 0
    error_message = "El modulo no debe crear su DLQ"
  }
  assert {
    condition     = keys(aws_sqs_queue_redrive_policy.external) == ["orders"]
    error_message = "Solo la cola que lo pidio tiene redrive externo"
  }
  assert {
    condition     = jsondecode(aws_sqs_queue_redrive_policy.external["orders"].redrive_policy).deadLetterTargetArn == aws_sqs_queue.sqs["orders-failed"].arn
    error_message = "El destino debe ser el ARN de la cola orders-failed"
  }
  assert {
    condition     = jsondecode(aws_sqs_queue_redrive_policy.external["orders"].redrive_policy).maxReceiveCount == 7
    error_message = "maxReceiveCount"
  }
}

run "redrive_por_arn" {
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 5
          dead_letter_target_arn = "arn:aws:sqs:us-east-1:123456789012:existing-failed"
        }
      }
    }
  }

  assert {
    condition     = length(aws_sqs_queue.dlq) == 0
    error_message = "El modulo no debe crear su DLQ"
  }
  assert {
    condition     = jsondecode(aws_sqs_queue_redrive_policy.external["orders"].redrive_policy).deadLetterTargetArn == "arn:aws:sqs:us-east-1:123456789012:existing-failed"
    error_message = "El destino debe ser el ARN externo"
  }
  assert {
    condition     = jsondecode(aws_sqs_queue_redrive_policy.external["orders"].redrive_policy).maxReceiveCount == 5
    error_message = "maxReceiveCount debe tomarse de la configuracion"
  }
}

run "mezcla_dlq_modulo_y_externo" {
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      a = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count = 3
        }
      }
      b = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 3
          dead_letter_target_key = "b-failed"
        }
      }
      b-failed = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
      }
    }
  }

  assert {
    condition     = keys(aws_sqs_queue.dlq) == ["a"] && keys(aws_sqs_queue_redrive_policy.external) == ["b"]
    error_message = "a usa la DLQ del modulo y b el destino externo"
  }
  assert {
    condition     = jsondecode(aws_sqs_queue.sqs["a"].redrive_policy).deadLetterTargetArn == aws_sqs_queue.dlq["a"].arn
    error_message = "a conserva el redrive en linea hacia su DLQ"
  }
  assert {
    condition     = aws_sqs_queue.sqs["a"].redrive_policy == local.inline_redrive_policy["a"]
    error_message = "La cola usa el redrive en linea calculado por el modulo"
  }
  # La cola con destino externo no declara redrive en linea: lo gestiona solo el recurso externo
  assert {
    condition     = local.inline_redrive_policy["b"] == null && local.inline_redrive_policy["b-failed"] == null
    error_message = "Una cola con destino externo no debe gestionar redrive en linea (doble gestion)"
  }
}

run "caso_generico_principal_hacia_failed_con_triggers_pausados" {
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      input = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 3
          dead_letter_target_key = "input-failed"
        }
        lambda_trigger = {
          enabled      = true
          function_arn = "arn:aws:lambda:us-east-1:123456789012:function:worker"
          paused       = true
        }
      }
      input-failed = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        lambda_trigger = {
          enabled      = true
          function_arn = "arn:aws:lambda:us-east-1:123456789012:function:worker"
          paused       = true
        }
      }
    }
  }

  assert {
    condition     = keys(aws_lambda_event_source_mapping.sqs_trigger) == ["input", "input-failed"]
    error_message = "Ambos mappings existen"
  }
  assert {
    condition     = alltrue([for m in aws_lambda_event_source_mapping.sqs_trigger : m.enabled == false])
    error_message = "Ambos mappings deben estar pausados"
  }
  assert {
    condition     = aws_sqs_queue.sqs["input-failed"].name == "pragma-app-dev-sqs-input-failed"
    error_message = "Nombre de la cola failed"
  }
  assert {
    condition     = keys(aws_sqs_queue_redrive_policy.external) == ["input"]
    error_message = "Solo input tiene redrive externo"
  }
}

run "rechaza_arn_y_clave_a_la_vez" {
  command   = plan
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 3
          dead_letter_target_key = "orders-failed"
          dead_letter_target_arn = "arn:aws:sqs:us-east-1:123456789012:existing-failed"
        }
      }
      orders-failed = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
      }
    }
  }

  expect_failures = [var.sqs_config]
}

run "rechaza_clave_inexistente" {
  command   = plan
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 3
          dead_letter_target_key = "no-existe"
        }
      }
    }
  }

  expect_failures = [var.sqs_config]
}

run "rechaza_clave_propia" {
  command   = plan
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 3
          dead_letter_target_key = "orders"
        }
      }
    }
  }

  expect_failures = [var.sqs_config]
}

run "rechaza_clave_vacia" {
  command   = plan
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 3
          dead_letter_target_key = ""
        }
      }
    }
  }

  expect_failures = [var.sqs_config]
}

run "rechaza_arn_vacio" {
  command   = plan
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      orders = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count      = 3
          dead_letter_target_arn = ""
        }
      }
    }
  }

  expect_failures = [var.sqs_config]
}

# Consumidor con colas con y sin redrive_policy / lambda_trigger (null explicito u omitido):
# no debe fallar en ninguna version de Terraform soportada (antes de 1.12 && y || no cortocircuitan)
run "colas_con_y_sin_redrive_ni_trigger" {
  providers = { aws.project = aws.project }

  variables {
    sqs_config = {
      plain = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy             = null
        lambda_trigger             = null
      }
      with-dlq = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count = 3
        }
      }
      with-trigger = {
        application                = "app"
        delay_seconds              = 0
        max_message_size           = 262144
        message_retention_seconds  = 345600
        receive_wait_time_seconds  = 0
        visibility_timeout_seconds = 30
        fifo_queue                 = false
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        lambda_trigger = {
          enabled      = true
          function_arn = "arn:aws:lambda:us-east-1:123456789012:function:worker"
        }
      }
    }
  }

  assert {
    condition     = keys(aws_sqs_queue.dlq) == ["with-dlq"] && length(aws_sqs_queue_redrive_policy.external) == 0
    error_message = "Solo with-dlq tiene DLQ propia y no hay redrive externo"
  }
  assert {
    condition     = keys(aws_lambda_event_source_mapping.sqs_trigger) == ["with-trigger"] && aws_lambda_event_source_mapping.sqs_trigger["with-trigger"].enabled == true
    error_message = "Solo with-trigger tiene mapping, activo por defecto"
  }
}
