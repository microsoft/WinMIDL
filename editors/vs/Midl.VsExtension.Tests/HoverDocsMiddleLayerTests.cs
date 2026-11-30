// Copyright (c) Microsoft Corporation.
// Licensed under the MIT License.

using System;
using System.Text.Json;
using System.Threading.Tasks;

namespace Midl.VsExtension.Tests
{
    public class HoverDocsMiddleLayerTests
    {
        [Theory]
        [InlineData("<meta name=\"description\" content=\"Represents a user's settings\">", "Represents a user's settings")]
        [InlineData("<meta content=\"Represents a user's settings\" name=\"description\">", "Represents a user's settings")]
        [InlineData("<meta name='description' content='An \"example\" value'>", "An \"example\" value")]
        [InlineData("<meta content='An \"example\" value' name='description'>", "An \"example\" value")]
        public async Task HoverDescription_PreservesQuotesInsideAttributeAsync(string html, string expected)
        {
            string url = "https://learn.microsoft.com/" + Guid.NewGuid().ToString("N");
            string args = Uri.EscapeDataString(JsonSerializer.Serialize(new[] { url }));
            string hover = $"[📖 View on Microsoft Learn](command:midl.openDocs?{args})";
            using JsonDocument request = JsonDocument.Parse("{}");
            using JsonDocument response = JsonDocument.Parse(JsonSerializer.Serialize(new
            {
                contents = new { kind = "markdown", value = hover }
            }));
            var layer = new HoverDocsMiddleLayer(_ => Task.FromResult(html));

            using JsonDocument? result = await layer.HandleRequestAsync(
                "textDocument/hover", request, _ => Task.FromResult<JsonDocument?>(response));

            Assert.NotNull(result);
            Assert.Contains(expected, result.RootElement.GetProperty("contents").GetProperty("value").GetString());
        }
    }
}
