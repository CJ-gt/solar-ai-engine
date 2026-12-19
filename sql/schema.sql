-- ============================================================================
-- SolarAI Engine — Schema PostgreSQL + pgvector (Supabase)
-- Proyecto Capstone de Automatización con IA (energía solar + equipo comercial)
-- ============================================================================

-- 1. Habilitar extensión vectorial para RAG (fichas técnicas)
create extension if not exists vector;

-- 2. Catálogo real de equipos (Energía Solar + Equipo Comercial)
create table if not exists public.equipos (
  id bigserial primary key,
  sku text unique not null,
  categoria text not null check (categoria in ('solar_ongrid', 'solar_baterias', 'calentador', 'comercial_hielo', 'comercial_bebidas')),
  nombre text not null,
  descripcion text not null,
  capacidad_kwh_mes integer default 0,
  precio_gtq numeric(10, 2) not null,
  garantia_anos integer default 1,
  activo boolean default true,
  created_at timestamptz default now()
);

-- 3. Leads / Clientes potenciales
create table if not exists public.leads (
  id bigserial primary key,
  nombre text not null,
  telefono text not null,
  correo text,
  municipio text not null,
  distribuidora text,
  consumo_kwh integer,
  factura_mensual_gtq numeric(10, 2),
  prioridad text check (prioridad in ('ALTA', 'MEDIA', 'BAJA')) default 'MEDIA',
  created_at timestamptz default now()
);

-- 4. Cotizaciones emitidas por el Sub-Workflow WF3
create table if not exists public.cotizaciones (
  id bigserial primary key,
  codigo_cotizacion text unique not null,
  lead_id bigint references public.leads(id) on delete set null,
  equipo_sku text references public.equipos(sku),
  inversion_gtq numeric(10, 2) not null,
  ahorro_mensual_gtq numeric(10, 2) default 0,
  roi_meses numeric(6, 1) default 0,
  resumen_tecnico text,
  estado text default 'emitida',
  created_at timestamptz default now()
);

-- 5. Observabilidad: Registro global de errores (WF4: Error Trigger)
create table if not exists public.error_logs (
  id bigserial primary key,
  workflow_name text not null,
  node_name text,
  error_message text not null,
  execution_id text,
  created_at timestamptz default now()
);

-- 6. Tabla de documentos vectorizados para RAG (compatible con n8n Supabase Vector Store)
create table if not exists public.documents (
  id bigserial primary key,
  content text,
  metadata jsonb,
  embedding vector(3072)
);

-- Función de búsqueda semántica requerida por n8n Supabase Vector Store
create or replace function public.match_documents (
  query_embedding vector(3072),
  match_count int default 4,
  filter jsonb default '{}'
) returns table (
  id bigint,
  content text,
  metadata jsonb,
  similarity float
)
language plpgsql
as $$
#variable_conflict use_column
begin
  return query
  select
    id,
    content,
    metadata,
    1 - (documents.embedding <=> query_embedding) as similarity
  from documents
  where metadata @> filter
  order by documents.embedding <=> query_embedding
  limit match_count;
end;
$$;

-- 7. Datos semilla (catálogo demo de energía solar y equipo comercial)
insert into public.equipos (sku, categoria, nombre, descripcion, capacidad_kwh_mes, precio_gtq, garantia_anos)
values
  ('CAL-SOL-150', 'calentador', 'Calentador de Agua Solar 150L (Tubos al Vacío)', 'Ideal para familias de 3 a 4 personas. Ahorra hasta 80% en gas o electricidad para agua caliente.', 0, 5000.00, 5),
  ('KIT-BAT-GEL', 'solar_baterias', 'Kit Paneles Solares con Baterías de Gel (Respaldo)', 'Sistema solar con respaldo en baterías de gel para zonas con cortes de energía o consumo básico residencial.', 120, 7500.00, 3),
  ('SYS-ONGRID-3KW', 'solar_ongrid', 'Sistema Solar Conectado a la Red 3 kWp (On-Grid)', 'Sistema atado a la red eléctrica (EEGSA/ENERGUATE) con medidor bidireccional. Reduce facturas de Q500 a Q1,000/mes.', 420, 10000.00, 10),
  ('SYS-ONGRID-6KW', 'solar_ongrid', 'Sistema Solar Conectado a la Red 6 kWp (Residencial/Comercial)', 'Para casas grandes o comercios con facturas de Q1,100 a Q2,200/mes. Alto retorno de inversión.', 840, 19500.00, 10),
  ('COM-HIELO-100', 'comercial_hielo', 'Máquina de Hielo Comercial Automática', 'Producción continua de hielo en cubo para restaurantes, bares, hoteles y cafeterías.', 0, 12500.00, 2),
  ('COM-BEB-5SAB', 'comercial_bebidas', 'Máquina Dispensadora Comercial (5 Bebidas)', 'Dispensador comercial multifunción de 5 sabores para cafeterías, oficinas y tiendas de conveniencia.', 0, 9800.00, 2)
on conflict (sku) do nothing;

-- 8. Permisos explícitos para backend n8n (service_role con RLS habilitado)
grant usage on schema public to service_role;
grant all privileges on all tables in schema public to service_role;
grant all privileges on all sequences in schema public to service_role;
