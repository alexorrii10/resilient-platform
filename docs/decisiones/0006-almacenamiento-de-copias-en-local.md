# 0006: SeaweedFS para las copias en local

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Las copias de PostgreSQL necesitan un almacenamiento compatible con S3, también sin nube.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| MinIO | El de casi todos los tutoriales | Su repositorio está archivado: no recibe arreglos |
| SeaweedFS | Mantenido, un solo proceso | Menos conocido |
| Un volumen del clúster | Nada que instalar | La copia muere con lo que protege |

## Decisión

SeaweedFS en local y Azure Blob Storage en la nube. PostgreSQL no nota la diferencia, porque solo cambia el objeto `ObjectStore`.

## Consecuencias

- En local, la copia vive en el mismo ordenador. Sirve para ensayar la restauración, no para proteger datos.
- El servicio se llama `s3`, y Kubernetes inyectaba `S3_PORT=tcp://...`, que SeaweedFS lee como configuración. Se resolvió con `enableServiceLinks: false`.
