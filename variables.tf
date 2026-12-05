variable "sqs_config" {
  description = "Configuración de colas SQS"
  type = map(object({
    delay_seconds              = number
    max_message_size           = number
    message_retention_seconds  = number
    receive_wait_time_seconds  = number
    visibility_timeout_seconds = number
    fifo_queue                 = bool
    kms_master_key_id          = string
    dead_letter_queue          = bool
    statements = list(object({
      sid         = string
      actions     = list(string)
      resources   = list(string)
      effect      = string
      type        = string
      identifiers = list(string)
      condition = list(object({
        test     = string
        variable = string
        values   = list(string)
      }))
    }))
    application     = string
    additional_tags = optional(map(string), {})
    redrive_policy = optional(object({
      max_receive_count             = number
      dlq_message_retention_seconds = optional(number, 1209600) # 14 días por defecto
      # Destino externo (opcional). Si se define uno de los dos, el módulo NO crea su DLQ
      # propia para esta cola y apunta el redrive al destino indicado.
      dead_letter_target_arn = optional(string, null) # ARN de una cola existente fuera del módulo
      dead_letter_target_key = optional(string, null) # Clave de otra cola de este mismo sqs_config
    }), null)
    lambda_trigger = optional(object({
      enabled                            = bool                  # false = NO se crea el mapping
      paused                             = optional(bool, false) # true = se crea (o se mantiene) deshabilitado
      function_arn                       = string
      batch_size                         = optional(number, 10)
      maximum_batching_window_in_seconds = optional(number, 0)
      maximum_concurrency                = optional(number, null)
      function_response_types            = optional(list(string), [])
      filter_criteria = optional(list(object({
        pattern = string
      })), [])
    }), null)
  }))
  validation {
    condition     = length(var.sqs_config) > 0
    error_message = "Al menos una configuración de cola SQS debe ser proporcionada."
  }
  # Las condiciones usan el operador condicional (y no && / ||) para proteger el acceso a
  # redrive_policy: antes de Terraform 1.12 los operadores lógicos no cortocircuitan.
  validation {
    condition = alltrue([
      for k, v in var.sqs_config :
      v.redrive_policy == null ? true : !(v.redrive_policy.dead_letter_target_arn != null && v.redrive_policy.dead_letter_target_key != null)
    ])
    error_message = "En redrive_policy solo se puede definir uno de: dead_letter_target_arn o dead_letter_target_key."
  }
  validation {
    condition = alltrue([
      for k, v in var.sqs_config :
      v.redrive_policy == null ? true : (v.redrive_policy.dead_letter_target_key == null ? true : (v.redrive_policy.dead_letter_target_key != k && contains(keys(var.sqs_config), v.redrive_policy.dead_letter_target_key)))
    ])
    error_message = "redrive_policy.dead_letter_target_key debe ser la clave de OTRA cola definida en sqs_config."
  }
  validation {
    condition = alltrue([
      for k, v in var.sqs_config :
      v.redrive_policy == null ? true : (
        (v.redrive_policy.dead_letter_target_arn == null ? true : length(v.redrive_policy.dead_letter_target_arn) > 0) &&
        (v.redrive_policy.dead_letter_target_key == null ? true : length(v.redrive_policy.dead_letter_target_key) > 0)
      )
    ])
    error_message = "redrive_policy.dead_letter_target_arn y redrive_policy.dead_letter_target_key no pueden ser cadenas vacías."
  }
}

variable "functionality" {
  description = "Nombre del proyecto o funcionalidad"
  type        = string
  validation {
    condition     = length(var.functionality) > 0
    error_message = "El nombre de la funcionalidad no puede estar vacío."
  }
}

variable "client" {
  description = "Nombre del cliente para el que se crea el recurso"
  type        = string
  validation {
    condition     = length(var.client) > 0
    error_message = "El nombre del cliente no puede estar vacío."
  }
}

variable "environment" {
  description = "Entorno de despliegue (dev, qa, pdn, prod)"
  type        = string
  validation {
    condition     = contains(["dev", "qa", "pdn", "prod"], var.environment)
    error_message = "El entorno debe ser uno de: dev, qa, pdn, prod."
  }
}
