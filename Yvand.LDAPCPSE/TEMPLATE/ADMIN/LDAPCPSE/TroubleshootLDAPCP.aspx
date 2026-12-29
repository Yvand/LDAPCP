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
            public const string ClaimsProviderName = "LDAPCPSE";
            public const string TypeName = "Yvand.LdapClaimsProvider.LDAPCPSE";
        }

        protected override void OnInit(EventArgs e)
        {
            base.OnInit(e);
            Response.Cache.SetCacheability(HttpCacheability.NoCache);
            Response.Cache.SetNoStore();
        }

        protected override void OnLoad(EventArgs e)
        {
            base.OnLoad(e);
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
                string filter = RequiredText(TxtDefaultFilter, "Default LDAP filter");
                int resultLimit = ReadNumber(TxtResultLimit, "Result limit", 1000);
                int timeout = ReadNumber(TxtSearchTimeout, "Search timeout", 300);
                // Match LDAPCP's use of the application-pool identity, not the browsing administrator's identity.
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (Domain domain = Domain.GetComputerDomain())
                    using (DirectoryEntry root = domain.GetDirectoryEntry())
                    {
                        SearchDirectory(root, filter, new string[] { "distinguishedName" }, resultLimit, timeout, LblDefaultResults);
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
                string server = RequiredText(TxtLdapServer, "LDAP server");
                string username = RequiredText(TxtLdapUser, "LDAP username");
                string filter = RequiredText(TxtCustomFilter, "Custom LDAP filter");
                string searchBase = TxtLdapBase.Text.Trim();
                int resultLimit = ReadNumber(TxtResultLimit, "Result limit", 1000);
                int timeout = ReadNumber(TxtSearchTimeout, "Search timeout", 300);
                System.DirectoryServices.AuthenticationTypes authentication = ReadAuthentication(TxtLdapAuthentication.Text);
                string[] properties = TxtPropertiesToLoad.Text.Split(new char[] { ',' }, StringSplitOptions.RemoveEmptyEntries);
                for (int i = 0; i < properties.Length; i++)
                {
                    properties[i] = properties[i].Trim();
                    if (properties[i].Length == 0)
                    {
                        throw new ArgumentException("Requested properties must contain LDAP attribute names separated by commas.");
                    }
                }
                if (String.IsNullOrEmpty(TxtLdapPassword.Text))
                {
                    throw new ArgumentException("Enter an LDAP password.");
                }

                string password = TxtLdapPassword.Text;
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (DirectoryEntry root = new DirectoryEntry("LDAP://" + server + "/" + searchBase,
                        username, password, authentication))
                    {
                        LblCustomResults.Text = "<p>LDAP account: " + Html(username) + "</p>";
                        SearchDirectory(root, filter, properties, resultLimit, timeout, LblCustomResults);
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

        private static string RequiredText(TextBox input, string name)
        {
            if (String.IsNullOrWhiteSpace(input.Text))
            {
                throw new ArgumentException(name + " is required.");
            }
            return input.Text.Trim();
        }

        private static int ReadNumber(TextBox input, string name, int maximum)
        {
            int value;
            if (!Int32.TryParse(input.Text, out value) || value < 1 || value > maximum)
            {
                throw new ArgumentException(name + " must be a whole number between 1 and " + maximum + ".");
            }
            return value;
        }

        private static System.DirectoryServices.AuthenticationTypes ReadAuthentication(string input)
        {
            System.DirectoryServices.AuthenticationTypes flags = System.DirectoryServices.AuthenticationTypes.None;
            foreach (string part in input.Split(','))
            {
                string name = part.Trim();
                if (!Enum.IsDefined(typeof(System.DirectoryServices.AuthenticationTypes), name))
                {
                    throw new ArgumentException("Authentication must contain comma-separated AuthenticationTypes names, for example Secure, Signing. Names are case-sensitive.");
                }
                flags |= (System.DirectoryServices.AuthenticationTypes)Enum.Parse(typeof(System.DirectoryServices.AuthenticationTypes), name);
            }
            return flags;
        }

        private void SearchDirectory(DirectoryEntry root, string filter, string[] propertiesToLoad, int resultLimit, int timeout, Literal output)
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
                searcher.SizeLimit = resultLimit;
                searcher.ClientTimeout = TimeSpan.FromSeconds(timeout);
                searcher.ServerTimeLimit = TimeSpan.FromSeconds(timeout);
                searcher.PropertiesToLoad.AddRange(propertiesToLoad);
                using (SearchResultCollection results = searcher.FindAll())
                {
                    output.Text += "<p><strong>LDAP search succeeded.</strong> Found " + results.Count + " result(s).</p>";
                    if (results.Count == 0)
                    {
                        output.Text += "<p>The connection worked, but no visible entry matched the filter. Check the search base, filter and account's read permissions.</p>";
                    }
                    if (results.Count >= resultLimit)
                    {
                        output.Text += "<p>The result limit was reached; more entries may match. Narrow the filter or increase the result limit.</p>";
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
    <h2>How to open and use this page</h2>
    <ul>
        <li>In Central Administration, open <strong>Security</strong>, then select <strong>Troubleshoot LDAPCP</strong> in the <strong>LDAPCP Second Edition - Claims provider for LDAP and Active Directory</strong> section.</li>
        <li>To open this page from any SharePoint site, an administrator can manually copy <code>16\TEMPLATE\ADMIN\LDAPCPSE\TroubleshootLDAPCP.aspx</code> to <code>16\TEMPLATE\LAYOUTS\TroubleshootLDAPCP.aspx</code> under the SharePoint installation folder on every server that may serve the request. Then browse to <code>https://your-sharepoint-site/_layouts/15/TroubleshootLDAPCP.aspx</code>, replacing the site URL with your own. The <code>15</code> URL segment is also used by SharePoint Subscription Edition.</li>
        <li>This page adds no farm-administrator check; normal SharePoint access controls still apply. When copied to LAYOUTS, users allowed to open it can run LDAP queries under the application-pool account and view directory results. Deploy copies only where that access is appropriate. The default LDAP test runs under the application-pool account serving that request, which may differ from the Central Administration account. The claims shown belong to the current request.</li>
    </ul>
    <p>
        Enter your filters and connection details below, then run the appropriate test. Values apply only to these diagnostics and are not saved to LDAPCP.
        Remove manually copied pages when troubleshooting is complete.
    </p>
    <asp:Literal ID="LblEnvironment" runat="server" />

    <h2>Search limits (both tests)</h2>
    <p>
        <asp:Label ID="LblResultLimit" runat="server" AssociatedControlID="TxtResultLimit" Text="Maximum entries (1-1000):" />
        <asp:TextBox ID="TxtResultLimit" runat="server" Text="50" Columns="6" />
        <asp:Label ID="LblSearchTimeout" runat="server" AssociatedControlID="TxtSearchTimeout" Text="Search timeout in seconds (1-300):" />
        <asp:TextBox ID="TxtSearchTimeout" runat="server" Text="15" Columns="6" />
    </p>

    <h2>1. Test the default LDAP connection</h2>
    <p>
        Discovers the computer's Active Directory domain with <code>Domain.GetComputerDomain()</code>, opens its directory entry,
        and searches using the filter below. No explicit credentials are supplied: the test runs under the
        application-pool identity, as LDAPCP does. It returns distinguished names of matching entries.
        A computer that is not joined to an Active Directory domain cannot use this test.
    </p>
    <p>
        <asp:Label ID="LblDefaultFilter" runat="server" AssociatedControlID="TxtDefaultFilter" Text="Default LDAP filter:" />
        <asp:TextBox ID="TxtDefaultFilter" runat="server" Text="(&amp;(objectClass=user)(|(sAMAccountName=yvand)(cn=yvand)))" Columns="90" />
    </p>
    <asp:Button ID="BtnDefaultConnection" runat="server" Text="Test default LDAP connection" OnClick="TestDefaultConnection" CausesValidation="false" />
    <asp:Literal ID="LblDefaultResults" runat="server" />

    <h2>2. Test a custom LDAP connection</h2>
    <p>
        Uses the connection details below. Enter authentication flags as comma-separated, case-sensitive
        <code>System.DirectoryServices.AuthenticationTypes</code> names, for example <code>Secure, Signing</code>.
        For LDAPS, set the server and port (for example <code>contoso.local:636</code>) and add
        <code>SecureSocketsLayer</code>; do not disable certificate validation.
        Leave requested properties empty to return all available properties, or enter comma-separated attributes such as <code>cn, mail</code>.
        Binary values are displayed as Base64. The base DN may be empty to use the server's default naming context.
    </p>
    <asp:Panel ID="PnlCustomConnection" runat="server" DefaultButton="BtnCustomConnection">
    <p>
        <asp:Label ID="LblLdapServer" runat="server" AssociatedControlID="TxtLdapServer" Text="LDAP server (host or host:port, without LDAP://):" /><br />
        <asp:TextBox ID="TxtLdapServer" runat="server" Text="contoso.local" Columns="60" />
    </p>
    <p>
        <asp:Label ID="LblLdapBase" runat="server" AssociatedControlID="TxtLdapBase" Text="Base distinguished name:" /><br />
        <asp:TextBox ID="TxtLdapBase" runat="server" Text="DC=contoso,DC=local" Columns="90" />
    </p>
    <p>
        <asp:Label ID="LblLdapUser" runat="server" AssociatedControlID="TxtLdapUser" Text="LDAP username:" /><br />
        <asp:TextBox ID="TxtLdapUser" runat="server" Text="contoso\spfarm" Columns="60" />
    </p>
    <p>
        <asp:Label ID="LblLdapAuthentication" runat="server" AssociatedControlID="TxtLdapAuthentication" Text="Authentication flags:" /><br />
        <asp:TextBox ID="TxtLdapAuthentication" runat="server" Text="Secure, Signing" Columns="60" />
    </p>
    <p>
        <asp:Label ID="LblCustomFilter" runat="server" AssociatedControlID="TxtCustomFilter" Text="Custom LDAP filter:" /><br />
        <asp:TextBox ID="TxtCustomFilter" runat="server" Text="(&amp;(objectClass=user)(|(sAMAccountName=yvand*)(cn=yvand*)))" Columns="90" />
    </p>
    <p>
        <asp:Label ID="LblPropertiesToLoad" runat="server" AssociatedControlID="TxtPropertiesToLoad" Text="Requested properties (optional):" /><br />
        <asp:TextBox ID="TxtPropertiesToLoad" runat="server" Columns="90" />
    </p>
    <p>
        <asp:Label ID="LblLdapPassword" runat="server" AssociatedControlID="TxtLdapPassword" Text="LDAP password (not saved):" />
        <asp:TextBox ID="TxtLdapPassword" runat="server" TextMode="Password" EnableViewState="false" autocomplete="off" />
        <asp:Button ID="BtnCustomConnection" runat="server" Text="Test custom LDAP connection" OnClick="TestCustomConnection" CausesValidation="false" />
    </p>
    </asp:Panel>
    <asp:Literal ID="LblCustomResults" runat="server" />
    <p>
        Each search uses the maximum entries and client/server search timeout entered above (50 entries and 15 seconds by default).
        Domain discovery and LDAP binding can take longer. A successful search with zero results confirms connectivity, not that the requested user exists.
        Success here does not validate LDAPCP's saved filters, mappings, trust association or group augmentation.
        Central Administration may use a different application-pool account from your content web application.
    </p>

    <h2>Claims of the current user</h2>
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
