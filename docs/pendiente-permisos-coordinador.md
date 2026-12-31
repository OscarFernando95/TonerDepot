# Pendiente: permisos del Coordinador que concede el Administrador

**Estado:** sin implementar. Falta conversarlo con Oscar (pensado para cuando se haga la migración).

## Idea

El Administrador decide hasta dónde llega el Coordinador: desde su sesión puede conceder o quitar ciertos permisos
delicados al rol `Coordinador`.

## Permisos candidatos

Hoy el Coordinador puede hacer las cuatro cosas (los endpoints están abiertos a todo el personal).

| Permiso | Endpoints afectados | Por qué es delicado |
| --- | --- | --- |
| Ajustar existencias a mano | `POST api/inventory/adjustments` | Cambia el saldo sin una entrada ni un consumo que lo respalde. Es el más importante. Entradas y traspasos seguirían libres. |
| Eliminar zonas | `DELETE api/zones/{id}` | Afecta la asignación de técnicos. |
| Desactivar clientes y cancelar contratos | cambio de estado en `api/clients` y `api/contracts` | Detiene la operación de un cliente. |
| Editar modelos y kits | `api/asset-brands/{brandId}/models` y `.../base-items` | Los umbrales del modelo deciden cuándo se generan los mantenimientos. |

## Lo que implicaría

- Guardar los permisos concedidos (tabla nueva y migración).
- Validarlos en el servidor con una política de autorización; ocultar el botón no basta.
- Pantalla para el Administrador en web y app, y esconder o desactivar lo que el Coordinador no tenga.
- Decidir: si se concede por rol (todos los coordinadores) o por usuario, y con qué valores arranca para no quitarle
  a nadie algo que hoy usa.

## Ya es solo del Administrador

Marcar o quitar días no laborables, cambiar la ubicación principal del inventario, evaluar cronogramas al instante,
BI de tóner y usuarios.
