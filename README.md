# Módulo Terraform para AWS SQS

Este módulo permite crear y configurar colas Amazon SQS (Simple Queue Service) con todas las mejores prácticas de seguridad, nomenclatura y configuración según los estándares.

## Características

- Creación de colas SQS estándar y FIFO
- Soporte para colas de letra muerta (DLQ) con naming explícito
- Redrive Policy automática con creación de DLQ integrada
- Cifrado en reposo con AWS KMS
- Políticas de acceso personalizables
- Nomenclatura y etiquetado estandarizado
- Lambda triggers opcionales con soporte para batching, concurrencia y reporte de fallos parciales
- Lambda triggers que pueden mantenerse **pausados** (`paused`) sin destruir el event source mapping
- Redrive hacia una cola existente (ARN externo u otra cola del mismo `sqs_config`) sin crear DLQ propia

## Uso

```hcl
module "sqs_queues" {
  source = "/ruta/al/modulo/sqs"
  providers = {
    aws.project = aws.principal  # Mapeo del proveedor con alias
  }

  client       = "pragma"
  functionality = "payments"
  environment  = "dev"

  sqs_config = {
    "orders" = {
      application               = "orders"
      delay_seconds             = 0
      max_message_size          = 262144
      message_retention_seconds = 345600
      receive_wait_time_seconds = 0
      visibility_timeout_seconds = 30
      fifo_queue                = false
      kms_master_key_id         = "alias/aws/sqs"
      dead_letter_queue         = false
      statements = [
        {
          sid         = "AllowLambdaAccess"
          actions     = ["sqs:SendMessage", "sqs:ReceiveMessage", "sqs:DeleteMessage"]
          resources   = ["*"]
          effect      = "Allow"
          type        = "Service"
          identifiers = ["lambda.amazonaws.com"]
          condition   = []
        }
      ]
      additional_tags = {
        service-tier = "standard"
        backup-policy = "none"
      }
      lambda_trigger = {
        enabled                            = true
        function_arn                       = "arn:aws:lambda:us-east-1:123456789012:function:process-orders"
        batch_size                         = 10
        maximum_batching_window_in_seconds = 5
        maximum_concurrency                = 5
        function_response_types            = ["ReportBatchItemFailures"]
        filter_criteria = [
          {
            pattern = jsonencode({
              body = {
                eventType = ["ORDER_CREATED", "ORDER_UPDATED"]
              }
            })
          }
        ]
      }
    },
    "orders-dead-letter" = {
      application               = "orders"
      delay_seconds             = 0
      max_message_size          = 262144
      message_retention_seconds = 1209600
      receive_wait_time_seconds = 0
      visibility_timeout_seconds = 30
      fifo_queue                = false
      kms_master_key_id         = "alias/aws/sqs"
      dead_letter_queue         = true
      statements                = []
      additional_tags = {
        service-tier = "standard"
        backup-policy = "none"
      }
    }
  }
}
```

## Configuración del proveedor AWS

Este módulo requiere un proveedor AWS con alias. Debes configurar el proveedor en tu archivo `providers.tf` y luego mapearlo al llamar al módulo:

1. **En el módulo principal** (donde defines tus recursos):

```hcl
# providers.tf
provider "aws" {
  alias   = "principal"
  region  = var.aws_region
  profile = var.profile
  
  default_tags {
    tags = var.common_tags
  }
}

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">=4.31.0"
    }
  }
}
```

2. **En el archivo donde llamas al módulo**:

```hcl
# main.tf
module "sqs_queues" {
  source = "/ruta/al/modulo/sqs"
  providers = {
    aws.project = aws.principal  # Mapeo del proveedor con alias
  }
  
  # Resto de la configuración...
}
```

## Inputs

| Nombre | Descripción | Tipo | Requerido | Default |
|--------|-------------|------|----------|---------|
| client | Nombre del cliente para el que se crea el recurso | string | sí | - |
| functionality | Nombre del proyecto o funcionalidad | string | sí | - |
| environment | Entorno de despliegue (dev, qa, pdn) | string | sí | - |
| sqs_config | Mapa de configuraciones para colas SQS | map(object) | sí | - |

### Estructura de sqs_config

```hcl
sqs_config = {
  "nombre-cola" = {
    application               = string
    delay_seconds             = number
    max_message_size          = number
    message_retention_seconds = number
    receive_wait_time_seconds = number
    visibility_timeout_seconds = number
    fifo_queue                = bool
    kms_master_key_id         = string
    dead_letter_queue         = bool
    statements = [
      {
        sid         = string
        actions     = list(string)
        resources   = list(string)
        effect      = string
        type        = string
        identifiers = list(string)
        condition = [
          {
            test     = string
            variable = string
            values   = list(string)
          }
        ]
      }
    ]
    additional_tags = {       # Opcional - Etiquetas adicionales específicas para este recurso
      key1 = "value1"
      key2 = "value2"
    }
    redrive_policy = {        # Opcional - Configuración de DLQ automática
      max_receive_count             = number   # Intentos antes de enviar a DLQ
      dlq_message_retention_seconds = number   # Opcional, default: 1209600 (14 días)
      dead_letter_target_arn        = string   # Opcional, default: null - ARN de una cola existente (no se crea DLQ propia)
      dead_letter_target_key        = string   # Opcional, default: null - Clave de otra cola de sqs_config (no se crea DLQ propia)
    }
    lambda_trigger = {        # Opcional - Configuración de Lambda trigger
      enabled                            = bool         # false = NO se crea el mapping
      paused                             = bool         # Opcional, default: false - true = se crea deshabilitado
      function_arn                       = string
      batch_size                         = number   # Opcional, default: 10
      maximum_batching_window_in_seconds = number   # Opcional, default: 0
      maximum_concurrency                = number   # Opcional, default: null
      function_response_types            = list(string) # Opcional, default: []
      filter_criteria = [                # Opcional, default: [] - Hasta 5 filtros
        {
          pattern = string              # Patrón JSON de hasta 4096 caracteres
        }
      ]
    }
  }
}
```

### Convenciones de nomenclatura

Para evitar problemas con los nombres de las colas, siga estas convenciones:

1. **Colas estándar**: Use nombres descriptivos sin sufijos especiales
   ```
   "orders" -> "pragma-payments-dev-sqs-orders"
   ```

2. **Colas de letra muerta (DLQ)**: Use nombres descriptivos y establezca `dead_letter_queue = true`
   ```
   "orders-dead-letter" -> "pragma-payments-dev-dlq-orders-dead-letter"
   ```

3. **Colas FIFO**: Use nombres descriptivos y establezca `fifo_queue = true` (el sufijo `.fifo` se añade automáticamente)
   ```
   "notifications" (con fifo_queue = true) -> "pragma-payments-dev-sqs-notifications.fifo"
   ```

4. **Colas de letra muerta FIFO**: Combine las convenciones anteriores
   ```
   "notifications-dead-letter" (con fifo_queue = true, dead_letter_queue = true) -> "pragma-payments-dev-dlq-notifications-dead-letter.fifo"
   ```

> **Nota**: Evite incluir "dlq" en las claves de su configuración cuando ya está estableciendo `dead_letter_queue = true`, ya que esto podría resultar en nombres duplicados.

## Cifrado con KMS

El módulo permite configurar el cifrado de las colas SQS utilizando AWS KMS. Para el campo `kms_master_key_id` puedes especificar:

1. **Clave administrada por AWS para SQS**:
   ```hcl
   kms_master_key_id = "alias/aws/sqs"
   ```

2. **Clave personalizada** (usando cualquiera de estos formatos):
   - ARN completo: `arn:aws:kms:region:account-id:key/key-id`
   - ID de clave: `key-id`
   - Alias de clave: `alias/nombre-del-alias`

3. **Cifrado administrado por SQS**:
   - Dejar el campo vacío: `kms_master_key_id = ""`

> **Nota**: Cuando se utiliza un alias, siempre debe incluirse el prefijo `alias/`.

## Etiquetado

El módulo maneja el etiquetado de la siguiente manera:

1. **Etiquetas obligatorias**: Se aplican a través del provider AWS usando `default_tags` en la configuración del provider.
   ```hcl
   provider "aws" {
     default_tags {
       tags = {
         environment = "dev"
         project     = "payments"
         owner       = "cloudops"
         client      = "pragma"
         area        = "infrastructure"
         provisioned = "terraform"
         datatype    = "operational"
       }
     }
   }
   ```

   > **Nota**: Todas las etiquetas obligatorias se proporcionan a través de `default_tags` en el proveedor AWS, lo que asegura una aplicación consistente en todos los recursos.

2. **Etiqueta Name**: Se genera automáticamente siguiendo el estándar de nomenclatura para cada recurso.

3. **Etiquetas adicionales por recurso**: Se pueden especificar etiquetas adicionales para cada cola SQS individualmente mediante el atributo `additional_tags` en la configuración de cada cola.

## Redrive Policy (Dead Letter Queue automática)

El módulo permite configurar una Redrive Policy que crea automáticamente una Dead Letter Queue (DLQ) asociada a la cola principal. Cuando un mensaje no puede ser procesado correctamente después de un número configurable de intentos, se redirige automáticamente a la DLQ para inspección y análisis posterior.

### Uso

Agregue el bloque `redrive_policy` en la configuración de la cola:

```hcl
"kb-docs" = {
  # ... configuración de la cola ...
  redrive_policy = {
    max_receive_count             = 3       # Enviar a DLQ después de 3 intentos fallidos
    dlq_message_retention_seconds = 1209600 # Opcional: retención en DLQ (default: 14 días)
  }
}
```

### Comportamiento

Cuando se especifica `redrive_policy`:

1. Se crea automáticamente una DLQ con nombre `{client}-{project}-{env}-dlq-{key}`
2. La DLQ hereda la misma configuración de cifrado KMS que la cola principal
3. Se configura el `redrive_policy` en la cola principal apuntando a la DLQ creada
4. La DLQ recibe su propia política de acceso (acceso completo al propietario de la cuenta)

### Parámetros de redrive_policy

| Parámetro | Descripción | Tipo | Requerido | Default |
|-----------|-------------|------|-----------|---------|
| max_receive_count | Número máximo de veces que un mensaje puede ser recibido antes de ser enviado a la DLQ | number | sí | - |
| dlq_message_retention_seconds | Tiempo de retención de mensajes en la DLQ (en segundos). Se ignora si se usa un destino externo | number | no | 1209600 (14 días) |
| dead_letter_target_arn | ARN de una cola existente (fuera del módulo) que actúa como DLQ. Excluyente con `dead_letter_target_key` | string | no | null |
| dead_letter_target_key | Clave de **otra** cola definida en el mismo `sqs_config` que actúa como DLQ. Excluyente con `dead_letter_target_arn` | string | no | null |

### Diferencia con `dead_letter_queue`

| Parámetro | Propósito | Crea DLQ | Configura Redrive |
|-----------|-----------|----------|-------------------|
| `dead_letter_queue = true` | Solo afecta el **naming** de la cola (prefijo `dlq-` en vez de `sqs-`) | No | No |
| `redrive_policy = { ... }` | Crea una DLQ real y configura la redirección automática de mensajes fallidos | Sí | Sí |

> **Nota**: Ambos parámetros son independientes. Use `redrive_policy` cuando necesite que los mensajes fallidos se muevan automáticamente a una DLQ. Use `dead_letter_queue = true` únicamente si quiere crear una cola con naming de DLQ (por ejemplo, para usarla como target de otra cola configurada externamente).

### Redrive hacia una cola existente

Si ya cuenta con la cola de fallos (creada fuera del módulo, o definida como otra entrada de `sqs_config`), indique el destino en `redrive_policy`. En ese caso el módulo **no** crea su DLQ `-dlq-{key}` para esa cola:

```hcl
"orders" = {
  # ... configuración de la cola ...
  redrive_policy = {
    max_receive_count      = 3
    dead_letter_target_key = "orders-failed"   # clave de otra cola del mismo sqs_config
    # dead_letter_target_arn = "arn:aws:sqs:us-east-1:123456789012:orders-failed"  # alternativa: cola fuera del módulo
  }
},
"orders-failed" = {
  # ... configuración de la cola de fallos (dead_letter_queue = false si se quiere el nombre sqs-orders-failed) ...
}
```

- Solo se puede definir uno de `dead_letter_target_arn` o `dead_letter_target_key`; la clave debe existir en `sqs_config` y ser distinta de la propia cola (validado con `terraform validate`/`plan`).
- Estos destinos se aplican con el recurso `aws_sqs_queue_redrive_policy` (`aws_sqs_queue_redrive_policy.external["{key}"]`) y no con el atributo en línea de `aws_sqs_queue`: una instancia de `aws_sqs_queue.sqs` no puede referenciar el ARN de otra instancia del mismo recurso sin generar un ciclo. Con la DLQ propia del módulo no cambia nada (sigue en línea).
- `dead_letter_target_arn` debe ser conocido en el plan (un literal, un `data "aws_sqs_queue"` o un ARN construido con una cadena interpolada, que requiere Terraform 1.6+). No pase `aws_sqs_queue.x.arn` de un recurso creado en el mismo `apply`: la pertenencia de la cola a `for_each` depende de que el valor no sea `null`, y un valor desconocido en el plan hace fallar el módulo (`Invalid for_each argument`). Para colas del mismo `sqs_config` use `dead_letter_target_key`.
- Ninguno de los dos campos admite una cadena vacía.
- Para adoptar un redrive ya existente en AWS: `terraform import 'module.<nombre>.aws_sqs_queue_redrive_policy.external["orders"]' <queue_url>`.
- El módulo no administra `redrive_allow_policy` (la cola destino puede restringir qué colas origen la usan); si la cola destino lo requiere, configúrelo donde se crea esa cola.

### Ejemplo completo con DLQ

```hcl
module "sqs_queues" {
  source = "/ruta/al/modulo/sqs"
  providers = {
    aws.project = aws.principal
  }

  client        = "pragma"
  functionality = "sopp"
  environment   = "dev"

  sqs_config = {
    "kb-docs-abc123" = {
      application                = ""
      delay_seconds              = 0
      max_message_size           = 262144
      message_retention_seconds  = 345600
      receive_wait_time_seconds  = 0
      visibility_timeout_seconds = 180
      fifo_queue                 = false
      kms_master_key_id          = "arn:aws:kms:us-east-1:123456789012:key/example-key-id"
      dead_letter_queue          = false
      statements = [
        {
          sid         = "AllowSNSSendMessage"
          actions     = ["sqs:SendMessage"]
          resources   = ["*"]
          effect      = "Allow"
          type        = "Service"
          identifiers = ["sns.amazonaws.com"]
          condition = [
            {
              test     = "ArnEquals"
              variable = "aws:SourceArn"
              values   = ["arn:aws:sns:us-east-1:123456789012:my-topic"]
            }
          ]
        }
      ]
      redrive_policy = {
        max_receive_count             = 3
        dlq_message_retention_seconds = 1209600
      }
      lambda_trigger = {
        enabled                            = true
        function_arn                       = "arn:aws:lambda:us-east-1:123456789012:function:orchestrator"
        batch_size                         = 100
        maximum_batching_window_in_seconds = 30
      }
      additional_tags = {
        service-tier  = "standard"
        backup-policy = "none"
      }
    }
  }
}
```

Este ejemplo crea:
- Cola principal: `pragma-sopp-dev-sqs-kb-docs-abc123`
- DLQ asociada: `pragma-sopp-dev-dlq-kb-docs-abc123`

Los mensajes que fallen 3 veces en la cola principal se mueven automáticamente a la DLQ.

## Lambda Triggers

El módulo permite configurar opcionalmente una función Lambda como consumidor de la cola SQS mediante `aws_lambda_event_source_mapping`. Para habilitarlo, agregue el bloque `lambda_trigger` en la configuración de la cola:

```hcl
"orders" = {
  # ... configuración de la cola ...
  lambda_trigger = {
    enabled                            = true
    function_arn                       = "arn:aws:lambda:us-east-1:123456789012:function:process-orders"
    batch_size                         = 10
    maximum_batching_window_in_seconds = 5
    maximum_concurrency                = 5
    function_response_types            = ["ReportBatchItemFailures"]
    filter_criteria = [
      {
        pattern = jsonencode({
          body = {
            eventType = ["ORDER_CREATED", "ORDER_UPDATED"]
          }
        })
      }
    ]
  }
}
```

### Parámetros de lambda_trigger

| Parámetro | Descripción | Tipo | Requerido | Default |
|-----------|-------------|------|-----------|---------|
| enabled | Controla si el mapping **se crea**. Con `false` el `aws_lambda_event_source_mapping` no existe (si ya existía, se destruye) | bool | sí | - |
| paused | Con `true` el mapping se crea (o se mantiene) con `enabled = false` en AWS, sin destruirlo. Solo aplica si `enabled = true` | bool | no | false |
| function_arn | ARN de la función Lambda | string | sí | - |
| batch_size | Número máximo de mensajes por lote | number | no | 10 |
| maximum_batching_window_in_seconds | Tiempo máximo de espera para acumular mensajes en un lote | number | no | 0 |
| maximum_concurrency | Número máximo de invocaciones concurrentes (scaling_config) | number | no | null |
| function_response_types | Tipos de respuesta de la función. Use `["ReportBatchItemFailures"]` para reporte de fallos parciales | list(string) | no | [] |
| filter_criteria | Lista de filtros de eventos. Cada filtro tiene un `pattern` JSON (hasta 4096 caracteres). Máximo 5 filtros. Si al menos uno coincide, Lambda procesa el evento. Ver [Filter Rule Syntax](https://docs.aws.amazon.com/lambda/latest/dg/invocation-eventfiltering.html#filtering-syntax) | list(object({pattern=string})) | no | [] |

> **`enabled` vs `paused`**: `enabled` decide si el recurso existe; `paused` decide si el recurso, existiendo, procesa mensajes. `enabled = false` destruye el mapping, mientras que `enabled = true` con `paused = true` lo conserva deshabilitado (útil para adoptar un mapping pausado existente, o para pausarlo y reactivarlo sin recrearlo). Si `enabled = false`, `paused` se ignora.
>
> | `enabled` | `paused` | Resultado |
> |-----------|----------|-----------|
> | `true` | `false` (default) | Mapping creado y activo |
> | `true` | `true` | Mapping creado y deshabilitado |
> | `false` | cualquiera | El mapping no existe |

> **Nota**: Si no se especifica `lambda_trigger` o se establece como `null`, no se creará ningún event source mapping para esa cola. La función Lambda debe tener los permisos IAM necesarios para consumir de la cola SQS (`sqs:ReceiveMessage`, `sqs:DeleteMessage`, `sqs:GetQueueAttributes`).

## Monitoreo

> **Nota importante**: Este módulo no incluye la creación de alarmas CloudWatch. Para implementar monitoreo y alertas, se recomienda utilizar el módulo específico de CloudWatch de Pragma CloudOps, que permite configurar alarmas para métricas de SQS como:
>
> - ApproximateNumberOfMessagesVisible (profundidad de cola)
> - ApproximateAgeOfOldestMessage (edad del mensaje más antiguo)
> - NumberOfMessagesReceived (mensajes recibidos)
> - NumberOfMessagesSent (mensajes enviados)
> - NumberOfMessagesDeleted (mensajes eliminados)
>
> Para las colas de letra muerta (DLQ), es especialmente importante configurar alarmas para la métrica `ApproximateNumberOfMessagesVisible` con un umbral de 0, para recibir alertas cuando haya mensajes en la DLQ.

## Outputs

| Nombre | Descripción |
|--------|-------------|
| sqs_info | Información de las colas SQS creadas, incluyendo ARN e ID |
| queue_urls | URLs de las colas SQS creadas |
| queue_arns | ARNs de las colas SQS creadas |
| queue_names | Nombres de las colas SQS creadas |
| lambda_event_source_mappings | Información de los Lambda triggers configurados, incluyendo UUID, ARN de la función y estado |
| dlq_arns | ARNs de las Dead Letter Queues creadas (solo colas con `redrive_policy` sin destino externo) |
| dlq_urls | URLs de las Dead Letter Queues creadas |
| dlq_names | Nombres de las Dead Letter Queues creadas |

## Mejores Prácticas Implementadas

- **Seguridad**: Cifrado en reposo con AWS KMS
- **Resiliencia**: Redrive Policy con DLQ automática para mensajes no procesables
- **Nomenclatura**: Estándar {client}-{functionality}-{environment}-{resource-type}-{resource-name}
- **Etiquetado**: Etiquetas completas según política (environment, project, owner, client) a través de `default_tags`
- **Modularización**: Estructura modular y reutilizable
- **Integración**: Lambda triggers opcionales para procesamiento de mensajes

## Configuración del Backend

> **Recomendación importante**: Para entornos de producción y colaboración en equipo, se recomienda configurar un backend remoto para almacenar el estado de Terraform (tfstate). Esto proporciona:
>
> - Bloqueo de estado para prevenir operaciones concurrentes
> - Respaldo y versionado del estado
> - Almacenamiento seguro de información sensible
> - Colaboración en equipo
>
> Ejemplo de configuración con S3 y DynamoDB:
>
> ```hcl
> terraform {
>   backend "s3" {
>     bucket         = "pragma-terraform-states"
>     key            = "sqs/terraform.tfstate"
>     region         = "us-east-1"
>     encrypt        = true
>     dynamodb_table = "terraform-locks"
>   }
> }
> ```
>
> Asegúrese de que el bucket S3 tenga el versionado habilitado y que la tabla DynamoDB tenga una clave primaria llamada `LockID`.

## Lista de verificación de cumplimiento

- [x] Nomenclatura de recursos conforme al estándar
- [x] Etiquetas obligatorias aplicadas a todos los recursos
- [x] Cifrado en tránsito y en reposo implementado
- [ ] Monitoreo y alertas (debe implementarse con el módulo CloudWatch)
- [x] Acceso de red restringido según principio de mínimo privilegio
- [x] Documentación actualizada
- [x] Estrategia de backup configurada (N/A para SQS)
- [x] Revisión de seguridad completada

Este módulo ha sido desarrollado siguiendo los estándares, garantizando una implementación segura, escalable y optimizada que cumple con todas las políticas de la organización. Pragma CloudOps recomienda revisar este código con su equipo de infraestructura antes de implementarlo en producción.
