# Pendiente de discutir: distancia del técnico por carretera

**Estado:** sin implementar. Falta que lo definamos entre los dos.

## Qué pasa hoy

La distancia de "Fuera de sitio" se calcula **en línea recta** (Haversine, `Toner.Application/Geo/GeoDistance.cs`),
no por carretera. En el sur de Colombia la diferencia es grande:

| Trayecto | El sistema (línea recta) | Google Maps (carretera) |
|---|---|---|
| Isnos → Neiva | 152 km | 232 km |
| Isnos → Florencia | unos 77 km | más de 150 km |

Aparte, hay marcas con ubicación mala: una quedó en Pitalito con un margen de error de 2 km (ubicación
por red, no por GPS). La distancia por carretera **no corrige** eso.

## Opciones

| Opción | Costo | A favor | En contra |
|---|---|---|---|
| **Google Routes** (la que más nos suena) | 10.000 consultas gratis al mes, luego unos 5 USD por cada 1.000 | Suele tener los mejores datos de vías; no hay servidor que mantener | Cuenta con tarjeta; las coordenadas van a Google; sus términos limitan guardar resultados |
| OSRM en servidor propio | Sin cobro por consulta; se paga el servidor | Las coordenadas no salen del sistema y se puede guardar el resultado | Instalar y actualizar mapas; puede tener huecos en zonas rurales |
| Mapbox | La página de precios indica hasta 100.000 gratis al mes | Margen amplio | Coordenadas a un tercero; revisar términos de almacenamiento |
| OpenRouteService | El plan gratis no permite uso comercial | Se puede instalar en servidor propio | La versión en la nube es paga para nuestro caso |

Precios consultados el 2026-12-29, algunos en fuentes de terceros. Confirmarlos antes de contratar:
<https://developers.google.com/maps/billing-and-pricing/pricing>

Ninguna opción exige configurar nada por cliente: se usa el punto que ya se marca en la sede.

## Antes de implementar Google Routes

- **Confirmar en sus términos si se puede guardar la distancia en la base** y mostrarla sin un mapa de Google.
  Es lo que más puede cambiar el diseño.
- Calcular solo cuando la marca queda fuera de sitio. Así el consumo queda muy por debajo del tope gratis.
- Calcular en el servidor: la clave nunca va en la app ni en la web, y el repo es público.
- Si el servicio falla, el check-in sigue funcionando y se muestra la distancia en línea recta.
- Poner tope de gasto y alertas en Google Cloud.
- Requiere migración (guardar la distancia por carretera) y va en su propia rama y PR.

## Mejoras que no dependen de esta decisión

- Indicar "en línea recta" junto a la distancia.
- Botón "Ver dónde estaba" que abra el punto en Google Maps.
- Aviso "Ubicación aproximada" cuando la precisión sea mala.
