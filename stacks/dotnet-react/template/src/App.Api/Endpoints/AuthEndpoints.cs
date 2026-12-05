using System.Security.Claims;
using App.Api.Security;
using App.Infrastructure.Identity;
using Microsoft.AspNetCore.Antiforgery;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.AspNetCore.Identity;

namespace App.Api.Endpoints;

public sealed record CredentialsRequest(string? Email, string? Password);

public sealed record AntiforgeryTokenResponse(string Token);

public sealed record MeResponse(Guid Id, string? Email, IReadOnlyList<string> Roles);

/// <summary>
/// Cookie sign-in for the same-origin SPA. The session cookie is HttpOnly, Secure and
/// SameSite=Strict; no token or key is ever returned to browser JavaScript.
/// </summary>
public static class AuthEndpoints
{
    public static IEndpointRouteBuilder MapAuthEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/auth").WithTags("Auth");
        group.MapGet("/antiforgery", GetAntiforgeryToken).AllowAnonymous();
        group.MapPost("/register", RegisterAsync).AllowAnonymous().RequireRateLimiting(RateLimitPolicies.AuthPolicy);
        group.MapPost("/login", LoginAsync).AllowAnonymous().RequireRateLimiting(RateLimitPolicies.AuthPolicy);
        group.MapPost("/logout", LogoutAsync);
        group.MapGet("/me", Me);
        return app;
    }

    /// <summary>
    /// Issues the antiforgery cookie (HttpOnly) and returns the matching request token, which the
    /// SPA sends back in the X-XSRF-TOKEN header. Fetch it again after login or logout, because
    /// the token is bound to the signed-in user.
    /// </summary>
    private static Ok<AntiforgeryTokenResponse> GetAntiforgeryToken(HttpContext context, IAntiforgery antiforgery)
    {
        var tokens = antiforgery.GetAndStoreTokens(context);
        return TypedResults.Ok(new AntiforgeryTokenResponse(tokens.RequestToken ?? string.Empty));
    }

    private static async Task<Results<Created, ValidationProblem>> RegisterAsync(CredentialsRequest request, UserManager<AppUser> users)
    {
        if (string.IsNullOrWhiteSpace(request.Email) || string.IsNullOrEmpty(request.Password))
        {
            return TypedResults.ValidationProblem(new Dictionary<string, string[]> { ["credentials"] = ["Email and password are required."] });
        }

        var user = new AppUser { UserName = request.Email.Trim(), Email = request.Email.Trim() };
        var result = await users.CreateAsync(user, request.Password);
        if (!result.Succeeded)
        {
            return TypedResults.ValidationProblem(new Dictionary<string, string[]>
            {
                ["credentials"] = [.. result.Errors.Select(e => e.Description)],
            });
        }

        return TypedResults.Created();
    }

    private static async Task<Results<NoContent, ProblemHttpResult>> LoginAsync(CredentialsRequest request, SignInManager<AppUser> signIn)
    {
        if (string.IsNullOrWhiteSpace(request.Email) || string.IsNullOrEmpty(request.Password))
        {
            return InvalidCredentials();
        }

        var result = await signIn.PasswordSignInAsync(request.Email.Trim(), request.Password, isPersistent: false, lockoutOnFailure: true);

        // One generic answer for unknown user, wrong password and lockout: no account enumeration.
        return result.Succeeded ? TypedResults.NoContent() : InvalidCredentials();
    }

    private static async Task<NoContent> LogoutAsync(SignInManager<AppUser> signIn)
    {
        await signIn.SignOutAsync();
        return TypedResults.NoContent();
    }

    private static Ok<MeResponse> Me(ClaimsPrincipal user) => TypedResults.Ok(new MeResponse(
        user.GetUserId(),
        user.FindFirstValue(ClaimTypes.Email) ?? user.FindFirstValue(ClaimTypes.Name),
        [.. user.FindAll(ClaimTypes.Role).Select(c => c.Value)]));

    private static ProblemHttpResult InvalidCredentials() =>
        TypedResults.Problem(statusCode: StatusCodes.Status401Unauthorized, title: "Invalid email or password.");
}
