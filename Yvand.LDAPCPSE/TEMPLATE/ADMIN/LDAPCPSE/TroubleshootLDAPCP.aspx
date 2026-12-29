<%@ Page Language="C#" AutoEventWireup="true" EnableViewState="false" Inherits="Microsoft.SharePoint.WebControls.LayoutsPageBase" DynamicMasterPageFile="~masterurl/default.master" %>

<%@ Assembly Name="$SharePoint.Project.AssemblyFullName$" %>
<%@ Assembly Name="System.DirectoryServices, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b03f5f7f11d50a3a" %>
<%@ Import Namespace="System" %>
<%@ Import Namespace="System.Diagnostics" %>
<%@ Import Namespace="System.DirectoryServices" %>
<%@ Import Namespace="System.DirectoryServices.ActiveDirectory" %>
<%@ Import Namespace="System.Security.Claims" %>
<%@ Import Namespace="System.Security.Principal" %>
<%@ Import Namespace="System.Text" %>
<%@ Import Namespace="System.Web" %>
<%@ Import Namespace="System.Web.UI.WebControls" %>
<%@ Import Namespace="Microsoft.SharePoint" %>
<%@ Import Namespace="Microsoft.SharePoint.Administration" %>
<%@ Import Namespace="Microsoft.SharePoint.Utilities" %>

<asp:Content ID="PageTitle" ContentPlaceHolderID="PlaceHolderPageTitle" runat="server">Troubleshoot LDAPCP</asp:Content>
<asp:Content ID="PageTitleInTitleArea" ContentPlaceHolderID="PlaceHolderPageTitleInTitleArea" runat="server">Validate your setup for LDAPCP Second Edition</asp:Content>
<asp:Content ID="Main" ContentPlaceHolderID="PlaceHolderMain" runat="server">
    <script runat="server" language="C#">
        public static class Config
        {
            // Edit these values to match the directory and user you want to test. Never store a password here.
            public const string DefaultFilter = "(&(objectClass=user)(|(sAMAccountName=yvand)(cn=yvand)))";
            public const string CustomFilter = "(&(objectClass=user)(|(sAMAccountName=yvand*)(cn=yvand*)))";
            public const string LdapServer = "contoso.local";
            public const string LdapBase = "DC=contoso,DC=local";
            public const string LdapUser = @"contoso\spfarm";
            public const AuthenticationTypes LdapAuthentication = AuthenticationTypes.Secure | AuthenticationTypes.Signing;
            // Leave empty to return all available properties, or use new string[] { "cn" } to restrict them.
            public static readonly string[] CustomPropertiesToLoad = new string[0];
            public const int ResultLimit = 50;
            public const int SearchTimeoutSeconds = 15;

            public const string ClaimsProviderName = "LDAPCPSE";
            public const string TypeName = "Yvand.LdapClaimsProvider.LDAPCPSE";
        }

        protected override void OnInit(EventArgs e)
        {
            base.OnInit(e);
            if (SPFarm.Local == null || !SPFarm.Local.CurrentUserIsAdministrator())
            {
                throw new HttpException(403, "This diagnostic page is restricted to SharePoint farm administrators.");
            }

            Response.Cache.SetCacheability(HttpCacheability.NoCache);
            Response.Cache.SetNoStore();
        }

        protected override void OnLoad(EventArgs e)
        {
            base.OnLoad(e);
            if (!Request.IsSecureConnection)
            {
                TxtLdapPassword.Enabled = false;
                BtnCustomConnection.Enabled = false;
                LblCustomResults.Text = "<p>Custom connection is disabled over HTTP. Open this page over HTTPS before entering a password.</p>";
            }

            try
            {
                Type providerType = typeof(Yvand.LdapClaimsProvider.LDAPCPSE);
                string version = FileVersionInfo.GetVersionInfo(providerType.Assembly.Location).FileVersion;
                LblEnvironment.Text = "<p>Server: " + Html(Environment.MachineName)
                    + "<br />LDAPCP file version: " + Html(version)
                    + "<br />ClaimsProviderName: " + Html(Config.ClaimsProviderName)
                    + "<br />TypeName: " + Html(Config.TypeName) + "</p>";
            }
            catch (Exception ex)
            {
                LblEnvironment.Text = "<p>Could not read the installed LDAPCP version: " + Html(DescribeError(ex)) + "</p>";
            }

            ListCurrentUserClaims();
        }

        protected void TestDefaultConnection(object sender, EventArgs e)
        {
            SPUtility.ValidateFormDigest();
            Stopwatch timer = Stopwatch.StartNew();
            try
            {
                // Match LDAPCP's use of the application-pool identity, not the browsing administrator's identity.
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (Domain domain = Domain.GetComputerDomain())
                    using (DirectoryEntry root = domain.GetDirectoryEntry())
                    {
                        SearchDirectory(root, Config.DefaultFilter, new string[] { "distinguishedName" }, LblDefaultResults);
                    }
                });
                LblDefaultResults.Text += "<p>Completed in " + timer.ElapsedMilliseconds + " ms.</p>";
            }
            catch (Exception ex)
            {
                LblDefaultResults.Text += "<p><strong>Default connection failed</strong> after "
                    + timer.ElapsedMilliseconds + " ms: " + Html(DescribeError(ex)) + "</p>";
            }
            finally
            {
                timer.Stop();
            }
        }

        protected void TestCustomConnection(object sender, EventArgs e)
        {
            SPUtility.ValidateFormDigest();
            Stopwatch timer = Stopwatch.StartNew();
            try
            {
                if (!Request.IsSecureConnection)
                {
                    LblCustomResults.Text = "<p>Custom connection not tested: open this page over HTTPS before entering a password.</p>";
                    return;
                }
                if (String.IsNullOrWhiteSpace(Config.LdapServer) || String.IsNullOrWhiteSpace(Config.LdapUser)
                    || String.IsNullOrEmpty(TxtLdapPassword.Text))
                {
                    LblCustomResults.Text = "<p>Custom connection not tested: set LdapServer and LdapUser in Config, and enter a password.</p>";
                    return;
                }

                string password = TxtLdapPassword.Text;
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (DirectoryEntry root = new DirectoryEntry("LDAP://" + Config.LdapServer + "/" + Config.LdapBase,
                        Config.LdapUser, password, Config.LdapAuthentication))
                    {
                        LblCustomResults.Text = "<p>LDAP account: " + Html(Config.LdapUser) + "</p>";
                        SearchDirectory(root, Config.CustomFilter, Config.CustomPropertiesToLoad, LblCustomResults);
                    }
                });
                LblCustomResults.Text += "<p>Completed in " + timer.ElapsedMilliseconds + " ms.</p>";
            }
            catch (Exception ex)
            {
                LblCustomResults.Text += "<p><strong>Custom connection failed</strong> after "
                    + timer.ElapsedMilliseconds + " ms: " + Html(DescribeError(ex)) + "</p>";
            }
            finally
            {
                TxtLdapPassword.Text = String.Empty;
                timer.Stop();
            }
        }

        private void SearchDirectory(DirectoryEntry root, string filter, string[] propertiesToLoad, Literal output)
        {
            using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
            {
                output.Text += "<p>Windows execution identity: " + Html(identity.Name)
                    + "<br />LDAP path: " + Html(root.Path)
                    + "<br />Authentication: " + Html(root.AuthenticationType.ToString())
                    + "<br />Filter: " + Html(filter) + "</p>";
            }

            using (DirectorySearcher searcher = new DirectorySearcher(root, filter))
            {
                searcher.SearchScope = SearchScope.Subtree;
                searcher.SizeLimit = Config.ResultLimit;
                searcher.ClientTimeout = TimeSpan.FromSeconds(Config.SearchTimeoutSeconds);
                searcher.ServerTimeLimit = TimeSpan.FromSeconds(Config.SearchTimeoutSeconds);
                searcher.PropertiesToLoad.AddRange(propertiesToLoad);
                using (SearchResultCollection results = searcher.FindAll())
                {
                    output.Text += "<p><strong>LDAP search succeeded.</strong> Found " + results.Count + " result(s).</p>";
                    if (results.Count == 0)
                    {
                        output.Text += "<p>The connection worked, but no visible entry matched the filter. Check the search base, filter and account's read permissions.</p>";
                    }
                    if (results.Count >= Config.ResultLimit)
                    {
                        output.Text += "<p>The result limit was reached; more entries may match. Narrow the filter or increase ResultLimit in Config.</p>";
                    }

                    StringBuilder rows = new StringBuilder();
                    foreach (SearchResult result in results)
                    {
                        foreach (string propertyName in result.Properties.PropertyNames)
                        {
                            foreach (object value in result.Properties[propertyName])
                            {
                                byte[] bytes = value as byte[];
                                string text = bytes == null ? Convert.ToString(value) : "Base64: " + Convert.ToBase64String(bytes);
                                rows.Append("<tr><td>").Append(Html(result.Path)).Append("</td><td>")
                                    .Append(Html(propertyName)).Append("</td><td>").Append(Html(text)).Append("</td></tr>");
                            }
                        }
                    }
                    if (rows.Length > 0)
                    {
                        output.Text += "<table class='ms-listviewtable'><tr><th scope='col'>Entry</th><th scope='col'>Property</th><th scope='col'>Value</th></tr>"
                            + rows.ToString() + "</table>";
                    }
                }
            }
        }

        private void ListCurrentUserClaims()
        {
            ClaimsPrincipal principal = Page.User as ClaimsPrincipal;
            if (principal == null)
            {
                LblCurrentUserClaims.Text = "The current request does not expose a ClaimsPrincipal.";
                return;
            }

            int count = 0;
            StringBuilder rows = new StringBuilder();
            foreach (Claim claim in principal.Claims)
            {
                rows.Append("<tr><td>").Append(Html(claim.Type)).Append("</td><td>")
                    .Append(Html(claim.Value)).Append("</td><td>").Append(Html(claim.OriginalIssuer)).Append("</td></tr>");
                count++;
            }
            LblCurrentUserClaims.Text = "The current request contains " + count + " claim(s).";
            LblCurrentUserClaimsList.Text = rows.ToString();
        }

        private static string DescribeError(Exception error)
        {
            string message = error.GetType().Name + " (0x" + error.HResult.ToString("X8") + "): " + error.Message;
            DirectoryServicesCOMException ldapError = error as DirectoryServicesCOMException;
            if (ldapError != null && !String.IsNullOrWhiteSpace(ldapError.ExtendedErrorMessage))
            {
                message += " LDAP server: " + ldapError.ExtendedErrorMessage;
            }
            return message;
        }

        private static string Html(string value)
        {
            return HttpUtility.HtmlEncode(value);
        }
    </script>
    <h2>Overview</h2>
    <p>
        This standalone page helps farm administrators troubleshoot <a href="https://ldapcp.com">LDAPCP Second Edition</a>.
        It uses inline C# and standard ASPX controls only: no code-behind, scripts or additional libraries.
        The LDAP tests do not read or change the saved LDAPCP configuration, and run only when you click their buttons.
    </p>
    <p>
        Open <code>/_admin/LDAPCPSE/TroubleshootLDAPCP.aspx</code> on Central Administration.
        Edit the <code>Config</code> section of <code>16\TEMPLATE\ADMIN\LDAPCPSE\TroubleshootLDAPCP.aspx</code>
        on the server serving this request to set your filters and custom connection details. Use HTTPS when supplying credentials.
        Do not store passwords in this file. Remove manually deployed copies when troubleshooting is complete.
    </p>
    <asp:Literal ID="LblEnvironment" runat="server" />

    <h2>1. Test the default LDAP connection</h2>
    <p>
        Discovers the computer's Active Directory domain with <code>Domain.GetComputerDomain()</code>, opens its directory entry,
        and searches using <code>Config.DefaultFilter</code>. No explicit credentials are supplied: the test runs under the
        application-pool identity, as LDAPCP does. It returns distinguished names of matching entries.
        A computer that is not joined to an Active Directory domain cannot use this test.
    </p>
    <asp:Button ID="BtnDefaultConnection" runat="server" Text="Test default LDAP connection" OnClick="TestDefaultConnection" CausesValidation="false" />
    <asp:Literal ID="LblDefaultResults" runat="server" />

    <h2>2. Test a custom LDAP connection</h2>
    <p>
        Uses <code>Config.LdapServer</code>, <code>Config.LdapBase</code>, <code>Config.LdapUser</code>,
        <code>Config.LdapAuthentication</code> and <code>Config.CustomFilter</code>.
        The default authentication flags are <code>Secure | Signing</code>.
        For LDAPS, set the server and port (for example <code>contoso.local:636</code>) and add
        <code>AuthenticationTypes.SecureSocketsLayer</code>; do not disable certificate validation.
        Leave <code>CustomPropertiesToLoad</code> empty to return all available properties, or restrict it to attributes such as <code>cn</code>.
        Binary values are displayed as Base64.
    </p>
    <p>
        <asp:Label ID="LblLdapPassword" runat="server" AssociatedControlID="TxtLdapPassword" Text="LDAP password (not saved):" />
        <asp:TextBox ID="TxtLdapPassword" runat="server" TextMode="Password" EnableViewState="false" autocomplete="off" />
        <asp:Button ID="BtnCustomConnection" runat="server" Text="Test custom LDAP connection" OnClick="TestCustomConnection" CausesValidation="false" />
    </p>
    <asp:Literal ID="LblCustomResults" runat="server" />
    <p>
        Each search is limited to 50 entries and uses 15-second client and server search timeouts by default; change
        <code>ResultLimit</code> and <code>SearchTimeoutSeconds</code> in Config if needed. Domain discovery and LDAP binding
        can take longer. A successful search with zero results confirms connectivity, not that the requested user exists.
        Success here does not validate LDAPCP's saved filters, mappings, trust association or group augmentation.
        Central Administration may use a different application-pool account from your content web application.
    </p>

    <h2>Claims of the current administrator</h2>
    <p>
        These are the claims of this request, not the user searched in LDAP. Central Administration normally uses Windows
        authentication, so these may differ from the claims on a site using your trusted identity provider.
    </p>
    <p><asp:Literal ID="LblCurrentUserClaims" runat="server" /></p>
    <table class="ms-listviewtable">
        <tr><th scope="col">Claim type</th><th scope="col">Claim value</th><th scope="col">Issuer</th></tr>
        <asp:Literal ID="LblCurrentUserClaimsList" runat="server" />
    </table>

    <h2>Next troubleshooting steps</h2>
    <ul>
        <li>Inspect the SharePoint ULS logs on the server handling the request. Filter Area on <code>LDAPCPSE</code>, then inspect the Configuration, LDAP Request, Claims Picking and Augmentation categories as appropriate.</li>
        <li>Verify that exactly one trusted identity token issuer uses <code>ClaimProviderName = LDAPCPSE</code>, and that the target web application's authentication settings use that trust.</li>
        <li>If raw LDAP searches work but the People Picker does not, compare the saved search base, connection filters, claim mappings, enabled-user/security-group filters and exact-match setting with this test.</li>
        <li>If users resolve but group permissions fail, check both global and per-connection augmentation settings. Compare AD authorization groups with LDAP membership attributes (<code>memberOf</code> / <code>uniquememberof</code>), including nested groups.</li>
    </ul>
    <p>
        See the <a href="https://ldapcp.com">LDAPCP documentation</a> for configuration guidance, or
        <a href="https://github.com/Yvand/LDAPCP/issues/">report an issue</a> with sanitized errors and relevant ULS entries.
        Directory results and claims may contain sensitive information; redact them before sharing.
    </p>
</asp:Content>
