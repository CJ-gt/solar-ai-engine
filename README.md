# SolarAI Engine — Arquitectura de Automatización con IA (n8n + Supabase + RAG)

Sistema modular de automatización y atención comercial con Inteligencia Artificial diseñado para el sector de **energía solar y equipamiento comercial en Guatemala** (sistemas *On-Grid*, kits con baterías de gel, calentadores solares y equipos comerciales).

## Qué demuestra este proyecto

* **Orquestación modular en n8n** (5 flujos independientes con responsabilidades claras, incluyendo sub-workflow `WF3`).
* **RAG real con PostgreSQL + `pgvector` (Supabase)** para responder dudas técnicas sin alucinar (ej. protección anti-isla en sistemas *On-Grid*).
* **Separación entre IA y cálculos críticos** (regla de producción: la IA extrae parámetros y un `Code Tool` determinista en JavaScript calcula kWp, ahorro en Quetzales y ROI).
* **Persistencia relacional con seguridad RLS** (tablas `equipos`, `leads`, `cotizaciones`, `error_logs` y `documents` con llaves foráneas reales).
* **Observabilidad global** mediante `Error Trigger` conectado a `error_logs`.
* **Integración multi-proveedor de LLMs** (Google Gemini para embeddings/análisis y APIs OpenAI-compatible como NVIDIA NIM para orquestación de herramientas).

---

## Arquitectura de Flujos

| Flujo | Función | Tecnologías clave |
|---|---|---|
| **`WF0 - Ingesta RAG`** | Lee `docs/fichas_tecnicas_solar_gt.txt`, aplica *chunking* (`500` chars / `100` overlap), genera vectores de `3072` dimensiones y los almacena en `pgvector`. | `Read/Write Files`, `Recursive Character Text Splitter`, `Embeddings Google Gemini` (`models/gemini-embedding-001`), `Supabase Vector Store` |
| **`WF2 - Agente Solar RAG + Cotizador`** | Agente conversacional con memoria por sesión y 3 herramientas: consulta RAG, dimensionamiento eléctrico determinista y llamada al sub-workflow `WF3`. | `AI Agent`, `Simple Memory`, `Supabase Vector Store Tool`, `Code Tool (JS)`, `Call n8n Workflow Tool` |
| **`WF3 - Registrar Lead y Cotización`** | Sub-workflow modular que inserta el cliente en `leads` (con sanitización de `prioridad`), toma el `id` retornado y crea la cotización `SOL-2026-XX` en `cotizaciones` mediante *Foreign Key*. | `When Executed by Another Workflow`, `Supabase Row Create` (`leads` → `cotizaciones`) |
| **`API Calificador de Leads con IA`** | Endpoint `POST /webhook/calificar-lead` que clasifica leads en JSON estricto (`ALTA`/`MEDIA`/`BAJA`), enruta con `Switch` y responde como API REST. | `Webhook`, `Basic LLM Chain`, `Structured Output Parser`, `Switch`, `Respond to Webhook` |
| **`WF4 - Error Trigger Global`** | Captura errores de ejecución en flujos vinculados (`workflow_name`, `node_name`, `error_message`, `execution_id`) y los guarda en PostgreSQL. | `Error Trigger`, `Supabase Row Create` (`error_logs`) |

---

## Esquema de Base de Datos (Supabase PostgreSQL)

Definido en [`sql/schema.sql`](sql/schema.sql):

* **`equipos`**: Catálogo técnico con precios en GTQ, capacidad (`kWh/mes`), garantía y validación `CHECK` por categoría.
* **`leads`**: Clientes potenciales con validación de tipos (`integer`, `numeric`) y prioridad (`ALTA`/`MEDIA`/`BAJA`).
* **`cotizaciones`**: Relación con `leads(id)` y `equipos(sku)` mediante *Foreign Keys*.
* **`documents`**: Almacén vectorial (`vector(3072)`) con función SQL `match_documents()` para búsqueda semántica.
* **`error_logs`**: Registro centralizado de excepciones de `WF4`.

Seguridad: **Row Level Security (RLS)** habilitado; el backend en n8n opera mediante `service_role` con permisos explícitos.

---

## Decisiones Técnicas Clave

1. **No dejar que el LLM haga matemáticas:** Para un consumo de `Q850/mes` (~`436 kWh/mes`), el `Code Tool` determinista calcula `3.63 kWp` usando Horas Sol Pico de Guatemala (`~5.0 HSP`) y `80%` de eficiencia, recomienda `SYS-ONGRID-3KW` (`Q10,000`), estima ahorro mensual (`Q819`) y retorno de inversión (`12.2 meses`).
2. **Validación estricta y sanitización defensiva en PostgreSQL:** El motor SQL rechazó cadenas vacías `""` en columnas `integer` y valores fuera del `CHECK` (`leads_prioridad_check`). Se reforzaron las descripciones de `$fromAI` y se agregó sanitización JS en `WF3` (`.trim().toUpperCase()` con respaldo `'MEDIA'`).
3. **Separación de ingesta vs. consulta (RAG):** `WF0` se ejecuta únicamente al actualizar fichas técnicas; `WF2` solo consulta vectores ya almacenados.
4. **Resiliencia y arquitectura modular:** `WF2` delega la escritura relacional (`leads` → `cotizaciones` con llave foránea real `lead_id`) al sub-workflow `WF3`, usa `Retry On Fail` y está vinculado a `WF4 - Error Trigger Global`.

---

## Estructura del Repositorio

```text
solar-ai-engine/
├── docs/
│   └── fichas_tecnicas_solar_gt.txt   # Base documental para RAG
├── sql/
│   └── schema.sql                     # Tablas, pgvector, match_documents y datos semilla
├── workflows/                         # Exportaciones JSON de n8n (sin credenciales)
└── README.md
```

## Cómo reproducirlo localmente

1. Crear un proyecto gratuito en Supabase y ejecutar `sql/schema.sql` en el *SQL Editor*.
2. Iniciar n8n localmente (`Node 22 LTS` + `n8n start`).
3. Configurar credenciales en n8n (`Supabase`, `Google Gemini`, y opcional `OpenAI-compatible` para NVIDIA NIM).
4. Importar los JSON de `workflows/`.
5. Ejecutar una vez `WF0 - Ingesta RAG` para poblar la tabla `documents`.
6. Probar `WF2 - Agente Solar RAG + Cotizador` y verificar los registros en `leads` y `error_logs`.

> **Nota de seguridad:** Los archivos `.json` exportados no contienen API keys ni contraseñas. Todas las credenciales se gestionan mediante el almacén de credenciales de n8n y/o variables seguras.

---

**Autor:** Cristian Pangan — Guatemala
