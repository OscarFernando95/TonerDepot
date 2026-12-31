using Toner.Domain.Entities;
using Toner.Domain.Enums;

namespace Toner.Application.Contracts;

// La fecha de una lectura de contador debe caer dentro de las fechas de un contrato VIGENTE. Con el contrato vencido o
// cancelado no se exige: el servicio se atiende igual y el técnico no puede quedar bloqueado por un contrato que ya terminó.
public static class ContractDateRule
{
    public static bool IsOutside(Contract contract, DateTime counterDate)
    {
        if (contract.Status != ContractStatus.Activo)
        {
            return false;
        }

        var date = counterDate.Date;
        return date < contract.StartDate.Date || (contract.EndDate.HasValue && date > contract.EndDate.Value.Date);
    }
}
