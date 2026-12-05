import DuostoreCore
import Foundation

public extension AppModel {
    /// Shows a client's sign-in request on the MCP screen, or clears it when it ended elsewhere (timed out,
    /// server stopped). Another sheet that is open stays; the request shows once it closes.
    func presentSignIn(_ request: MCPSignInRequest?) {
        signInRequest = request
        guard request != nil else { return }
        isPalettePresented = false
        route = .mcp
    }

    /// The sign-in request to show now: none while another sheet is up.
    var visibleSignInRequest: MCPSignInRequest? {
        isConnectSheetPresented || isTokenSheetPresented ? nil : signInRequest
    }

    /// Answers the request `id` if it is still the one showing; anything else is ignored, so a sheet that
    /// goes away after an answer cannot change it.
    func decideSignIn(_ id: String, allow: Bool) async {
        guard signInRequest?.id == id else { return }
        signInRequest = nil
        await repositories.mcp.decideSignIn(id, allow: allow)
    }
}
