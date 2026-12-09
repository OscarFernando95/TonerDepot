/// Regla única del contador: una lectura nueva nunca puede ser menor a la última registrada de la máquina.
/// El servidor la vuelve a validar; aquí solo se avisa y se bloquea el botón antes de enviar.
bool isCounterBelowLast(String text, num? last) {
  final value = int.tryParse(text.trim());
  return value != null && last != null && value < last;
}

String lastCounterText(num? last) => last != null
    ? 'Último contador registrado: ${last.toInt()}'
    : 'Sin contador registrado';

String? counterError(String text, num? last) => isCounterBelowLast(text, last)
    ? 'No puede ser menor al último registrado (${last!.toInt()}).'
    : null;
