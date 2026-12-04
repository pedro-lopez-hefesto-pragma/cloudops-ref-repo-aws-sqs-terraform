# Retrocompatibilidad: configuraciones que NO usan los campos nuevos.
# Las aserciones solo usan valores que ya produce la v1.0.5 (claves de for_each,
# nombres fisicos y atributos), por lo que este archivo pasa igual en esa version.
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

run "a_cola_simple" {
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
      }
    }
  }

  assert {
    condition     = keys(aws_sqs_queue.sqs) == ["orders"]
    error_message = "Solo debe existir la cola principal"
  }
  assert {
    condition     = aws_sqs_queue.sqs["orders"].name == "pragma-app-dev-sqs-orders"
    error_message = "Nombre fisico distinto al de v1.0.5"
  }
  assert {
    condition     = length(aws_sqs_queue.dlq) == 0 && length(aws_sqs_queue_policy.dlq_policy) == 0
    error_message = "No debe haber DLQ"
  }
  assert {
    condition     = length(aws_lambda_event_source_mapping.sqs_trigger) == 0
    error_message = "No debe haber mapping"
  }
  assert {
    condition     = keys(aws_sqs_queue_policy.sqs_policy) == ["orders"]
    error_message = "Debe existir la politica de la cola"
  }
}

run "b_cola_con_dlq_del_modulo" {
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
          max_receive_count             = 3
          dlq_message_retention_seconds = 604800
        }
      }
    }
  }

  assert {
    condition     = keys(aws_sqs_queue.dlq) == ["orders"] && keys(aws_sqs_queue_policy.dlq_policy) == ["orders"]
    error_message = "Debe existir exactamente una DLQ con clave orders"
  }
  assert {
    condition     = aws_sqs_queue.dlq["orders"].name == "pragma-app-dev-dlq-orders"
    error_message = "Nombre de DLQ distinto al de v1.0.5"
  }
  assert {
    condition     = aws_sqs_queue.dlq["orders"].message_retention_seconds == 604800
    error_message = "Retencion de la DLQ"
  }
  assert {
    condition     = jsondecode(aws_sqs_queue.sqs["orders"].redrive_policy).deadLetterTargetArn == aws_sqs_queue.dlq["orders"].arn
    error_message = "El redrive debe apuntar a la DLQ del modulo"
  }
  assert {
    condition     = jsondecode(aws_sqs_queue.sqs["orders"].redrive_policy).maxReceiveCount == 3
    error_message = "maxReceiveCount"
  }
}

run "b2_dlq_fifo" {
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
        fifo_queue                 = true
        kms_master_key_id          = ""
        dead_letter_queue          = false
        statements                 = []
        redrive_policy = {
          max_receive_count = 3
        }
      }
    }
  }

  assert {
    condition     = aws_sqs_queue.sqs["orders"].name == "pragma-app-dev-sqs-orders.fifo"
    error_message = "Nombre FIFO distinto al de v1.0.5"
  }
  assert {
    condition     = aws_sqs_queue.dlq["orders"].name == "pragma-app-dev-dlq-orders.fifo"
    error_message = "Nombre de DLQ FIFO distinto al de v1.0.5"
  }
}

run "c_trigger_habilitado" {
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
          batch_size   = 5
        }
      }
    }
  }

  assert {
    condition     = keys(aws_lambda_event_source_mapping.sqs_trigger) == ["orders"]
    error_message = "Debe existir el mapping con clave orders"
  }
  assert {
    condition     = aws_lambda_event_source_mapping.sqs_trigger["orders"].enabled == true
    error_message = "El mapping debe estar habilitado"
  }
  assert {
    condition     = aws_lambda_event_source_mapping.sqs_trigger["orders"].batch_size == 5
    error_message = "batch_size"
  }
}

run "d_trigger_enabled_false" {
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
        }
      }
    }
  }

  assert {
    condition     = length(aws_lambda_event_source_mapping.sqs_trigger) == 0
    error_message = "enabled = false no debe crear el mapping"
  }
  assert {
    condition     = keys(aws_sqs_queue.sqs) == ["orders"]
    error_message = "La cola sigue existiendo"
  }
}
