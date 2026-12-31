// La descripción automática llega como varias frases pegadas (una por regla): aquí cada una va en su renglón.
export function formatOrderDescription(text: string): string {
  return text.replace(/\.\s+(?=(Mantenimiento|Cambio de|Motivo:))/g, '.\n')
}
