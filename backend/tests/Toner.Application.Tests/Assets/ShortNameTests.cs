using Toner.Application.Assets;

namespace Toner.Application.Tests.Assets;

public class ShortNameTests
{
    [Theory]
    [InlineData("Yisset Muñoz", "Yisset Muñoz")]
    [InlineData("Melanie Moreno Capillas", "Melanie Moreno")]
    [InlineData("Jorge Eduardo Llanos Yate", "Jorge Llanos")]
    [InlineData("  Ethan  ", "Ethan")]
    public void PrimerNombreYPrimerApellido(string full, string expected) => Assert.Equal(expected, AssetService.ShortName(full));
}
