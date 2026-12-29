<%@ Page Language="C#" AutoEventWireup="true" EnableViewState="false" Inherits="Microsoft.SharePoint.WebControls.LayoutsPageBase" DynamicMasterPageFile="~masterurl/default.master" %>

<%@ Assembly Name="$SharePoint.Project.AssemblyFullName$" %>
<%@ Assembly Name="System.DirectoryServices, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b03f5f7f11d50a3a" %>
<%@ Assembly Name="System.DirectoryServices.AccountManagement, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089" %>
<%@ Import Namespace="System" %>
<%@ Import Namespace="System.Diagnostics" %>
<%@ Import Namespace="System.Collections.Generic" %>
<%@ Import Namespace="System.Linq" %>
<%@ Import Namespace="System.Net" %>
<%@ Import Namespace="System.Net.Sockets" %>
<%@ Import Namespace="System.Net.Security" %>
<%@ Import Namespace="System.Security.Authentication" %>
<%@ Import Namespace="System.Security.Cryptography.X509Certificates" %>
<%@ Import Namespace="System.Threading.Tasks" %>
<%@ Import Namespace="System.DirectoryServices" %>
<%@ Import Namespace="System.DirectoryServices.ActiveDirectory" %>
<%@ Import Namespace="System.DirectoryServices.AccountManagement" %>
<%@ Import Namespace="Microsoft.SharePoint.Administration.Claims" %>
<%@ Import Namespace="Microsoft.SharePoint.WebControls" %>
<%@ Import Namespace="Yvand.LdapClaimsProvider" %>
<%@ Import Namespace="Yvand.LdapClaimsProvider.Configuration" %>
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

            if (!IsPostBack && SPContext.Current != null)
            {
                TxtTargetUrl.Text = SPContext.Current.Web.Url;
            }
            ListCurrentUserClaims();
        }

        protected override void OnPreRender(EventArgs e)
        {
            TxtLdapPassword.Text = String.Empty;
            base.OnPreRender(e);
        }

        protected void TestDefaultConnection(object sender, EventArgs e)
        {
            SPUtility.ValidateFormDigest();
            Stopwatch timer = Stopwatch.StartNew();
            try
            {
                string filter = RequiredText(TxtDefaultFilter, "Default LDAP filter");
                string[] properties = ReadPropertiesToLoad();
                int resultLimit = ReadNumber(TxtResultLimit, "Result limit", 1000);
                int timeout = ReadNumber(TxtSearchTimeout, "Search timeout", 300);
                // Match LDAPCP's use of the application-pool identity, not the browsing administrator's identity.
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (Domain domain = Domain.GetComputerDomain())
                    using (DirectoryEntry root = domain.GetDirectoryEntry())
                    {
                        SearchDirectory(root, filter, properties, resultLimit, timeout, LblDefaultResults);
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
                System.DirectoryServices.AuthenticationTypes authentication = CustomAuthentication();
                Uri endpoint = ParseLdapEndpoint(server, (authentication & System.DirectoryServices.AuthenticationTypes.SecureSocketsLayer) != 0);
                string path = LdapPath(endpoint, searchBase);
                LblConnectionPath.Text = Html(path);
                string[] properties = ReadPropertiesToLoad();
                if (String.IsNullOrEmpty(TxtLdapPassword.Text))
                {
                    throw new ArgumentException("Enter an LDAP password.");
                }

                string password = TxtLdapPassword.Text;
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (DirectoryEntry root = new DirectoryEntry(path, username, password, authentication))
                    {
                        bool ldaps = (authentication & System.DirectoryServices.AuthenticationTypes.SecureSocketsLayer) != 0;
                        LblCustomResults.Text = "<p>LDAP account: " + Html(username) + "</p>";
                        Report(LblCustomResults, ldaps
                            ? "LDAPS selected: TLS is required for this connection; normal certificate validation applies. No plaintext fallback is attempted."
                            : "LDAP selected: this test does not require TLS. Select Use LDAPS to verify an LDAPS connection.");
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

        private string[] ReadPropertiesToLoad()
        {
            string[] properties = RequiredText(TxtPropertiesToLoad, "LDAP result properties").Split(',')
                .Select(name => name.Trim()).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
            foreach (string property in properties)
            {
                if (!System.Text.RegularExpressions.Regex.IsMatch(property, @"\A(?:[a-zA-Z][a-zA-Z0-9-]*|[0-9]+(?:\.[0-9]+)+)(?:;[a-zA-Z0-9-]+)*\z"))
                {
                    throw new ArgumentException("LDAP result properties must contain comma-separated attribute names, for example userPrincipalName, sAMAccountName, distinguishedName, cn. Empty items and wildcards are not supported.");
                }
            }
            return properties;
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

        private System.DirectoryServices.AuthenticationTypes CustomAuthentication()
        {
            System.DirectoryServices.AuthenticationTypes authentication = ReadAuthentication(TxtLdapAuthentication.Text);
            if (ChkUseLdaps.Checked) { authentication |= System.DirectoryServices.AuthenticationTypes.SecureSocketsLayer; }
            return authentication;
        }

        private static string LdapPath(Uri endpoint, string searchBase)
        {
            string host = endpoint.HostNameType == UriHostNameType.IPv6 ? "[" + endpoint.DnsSafeHost + "]" : endpoint.DnsSafeHost;
            return "LDAP://" + host + ":" + endpoint.Port + "/" + searchBase;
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
                        int entryStart = rows.Length;
                        foreach (string propertyName in propertiesToLoad)
                        {
                            foreach (object value in result.Properties[propertyName])
                            {
                                byte[] bytes = value as byte[];
                                string text = bytes == null ? Convert.ToString(value) : "Base64: " + Convert.ToBase64String(bytes);
                                rows.Append("<tr><td>").Append(Html(result.Path)).Append("</td><td>")
                                    .Append(Html(propertyName)).Append("</td><td>").Append(Html(text)).Append("</td></tr>");
                            }
                        }
                        if (rows.Length == entryStart)
                        {
                            rows.Append("<tr><td>").Append(Html(result.Path))
                                .Append("</td><td colspan='2'>None of the requested properties were returned (absent or unreadable).</td></tr>");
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

        private sealed class DiagnosticProvider : Yvand.LdapClaimsProvider.LDAPCPSE
        {
            public DiagnosticProvider(ClaimsProviderSettings settings) : base(Config.ClaimsProviderName, settings) { }

            public List<PickerEntity> ProcessResults(OperationContext context, List<LdapEntityProviderResult> results)
            {
                return ProcessLdapResults(context, results);
            }
        }

        private sealed class DiagnosticEntityProvider : LdapEntityProvider
        {
            public DiagnosticEntityProvider(IClaimsProviderSettings settings) : base(Config.ClaimsProviderName, settings) { }

            public string GetFilter(OperationContext context, DirectoryConnection connection)
            {
                return BuildFilter(context.CurrentClaimTypeConfigList, context.Input, context.ExactSearch,
                    String.IsNullOrWhiteSpace(connection.CustomFilter) ? null : connection);
            }
        }

        private readonly List<DirectoryEntry> diagnosticEntries = new List<DirectoryEntry>();

        private void RunDiagnostic(Literal output, Action action)
        {
            SPUtility.ValidateFormDigest();
            Stopwatch timer = Stopwatch.StartNew();
            try
            {
                action();
            }
            catch (Exception ex)
            {
                Report(output, "Diagnostic failed: " + DescribeError(ex));
                if (ex is UnauthorizedAccessException || ex is System.Security.SecurityException)
                {
                    Report(output, "The current request could not access the required resource. Saved-configuration diagnostics do not elevate access to SharePoint farm settings. Run them with an appropriately authorized account.");
                }
            }
            finally
            {
                foreach (DirectoryEntry entry in diagnosticEntries)
                {
                    try { entry.Dispose(); }
                    catch (Exception ex) { Report(output, "Directory-entry cleanup failed: " + DescribeError(ex)); }
                }
                diagnosticEntries.Clear();
                timer.Stop();
                Report(output, "Elapsed: " + timer.ElapsedMilliseconds + " ms. Server: " + Environment.MachineName
                    + ". UTC: " + DateTime.UtcNow.ToString("o"));
                try { Report(output, "ULS correlation: " + SPDiagnosticsService.Local.CorrelationVisibleID); }
                catch (Exception ex) { Report(output, "Could not read the ULS correlation ID: " + DescribeError(ex)); }
            }
        }

        private Uri TargetContext()
        {
            Uri context;
            if (!Uri.TryCreate(RequiredText(TxtTargetUrl, "Target SharePoint site URL"), UriKind.Absolute, out context)
                || (context.Scheme != Uri.UriSchemeHttp && context.Scheme != Uri.UriSchemeHttps))
            {
                throw new ArgumentException("Target SharePoint site URL must be an absolute HTTP or HTTPS URL.");
            }
            return context;
        }

        private static ClaimsProviderSettings SavedSettings()
        {
            LdapProviderConfiguration configuration = Yvand.LdapClaimsProvider.LDAPCPSE.GetConfiguration();
            if (configuration == null || configuration.Settings == null)
            {
                throw new InvalidOperationException("Saved LDAPCPSE configuration was not found or could not be read. Check permissions and the Configuration ULS category.");
            }
            ClaimsProviderSettings settings = ClaimsProviderSettings.GenerateFromEntraIDProviderSettings(configuration.Settings);
            if (settings.LdapConnections == null || settings.LdapConnections.Count == 0)
            {
                throw new InvalidOperationException("No LDAP connections are configured in the saved settings.");
            }
            settings.LdapConnections = settings.LdapConnections.Select(connection =>
            {
                if (connection == null) { throw new InvalidOperationException("The saved settings contain a null LDAP connection."); }
                DirectoryConnection copy = new DirectoryConnection();
                Utils.CopyPublicProperties(typeof(DirectoryConnection), connection, copy);
                return copy;
            }).ToList();
            return settings;
        }

        private DiagnosticProvider LoadProvider(Uri context, ClaimsProviderSettings settings = null)
        {
            SPClaimProviderDefinition definition = SPClaimProviderManager.Local.GetClaimProvider(Config.ClaimsProviderName);
            if (definition == null || !definition.IsEnabled || !definition.IsValid)
            {
                throw new InvalidOperationException("LDAPCPSE is not registered, is disabled, or its registration is invalid. Run the trust/site-context preflight.");
            }
            if (!Utils.IsClaimsProviderUsedInCurrentContext(context, Config.ClaimsProviderName)
                || Utils.GetSPTrustAssociatedWithClaimsProvider(Config.ClaimsProviderName) == null)
            {
                throw new InvalidOperationException("LDAPCPSE has no unique associated trust or is not used by the target web application. Run the preflight.");
            }
            if (!String.Equals(definition.TypeName, Config.TypeName, StringComparison.Ordinal))
            {
                throw new InvalidOperationException("The registered provider uses a custom type. These inline probes target the standard LDAPCPSE implementation and cannot validate that customization.");
            }
            settings = settings ?? SavedSettings();
            SPSecurity.RunWithElevatedPrivileges(delegate ()
            {
                foreach (DirectoryConnection connection in settings.LdapConnections) { diagnosticEntries.Add(connection.LdapEntry); }
            });
            DiagnosticProvider provider = new DiagnosticProvider(settings);
            if (!provider.ValidateSettings(context))
            {
                throw new InvalidOperationException("LDAPCPSE could not initialize for this target site. Run the preflight and inspect Configuration/Core ULS entries; no search result can be inferred.");
            }
            return provider;
        }

        private void ForEachConnection(IClaimsProviderSettings settings, Literal output, Action<DirectoryConnection> test)
        {
            foreach (DirectoryConnection connection in settings.LdapConnections)
            {
                Report(output, "Directory: " + (connection.UseDefaultADConnection ? "computer domain / process identity" : connection.LdapPath));
                try { test(connection); }
                catch (Exception ex) { Report(output, "This directory could not be tested: " + DescribeError(ex) + ". Continuing with other saved connections."); }
            }
        }

        private static void Report(Literal output, string message)
        {
            output.Text += "<p>" + Html(message) + "</p>";
        }

        private static string ClaimDetails(SPClaim claim)
        {
            return "Type=" + claim.ClaimType + "; Value=" + claim.Value + "; ValueType=" + claim.ValueType + "; Issuer=" + claim.OriginalIssuer;
        }

        private static IEnumerable<PickerEntity> SearchEntities(SPClaimProvider provider, Uri context, string input, int limit)
        {
            SPProviderHierarchyTree tree = provider.Search(context,
                new string[] { SPClaimEntityTypes.User, SPClaimEntityTypes.FormsRole }, input, null, limit);
            if (tree == null) { throw new InvalidOperationException("The provider returned no search hierarchy. Inspect ULS before drawing conclusions about directory results."); }
            List<PickerEntity> entities = new List<PickerEntity>();
            if (tree.EntityData != null) { entities.AddRange(tree.EntityData); }
            if (tree.Children != null)
            {
                foreach (SPProviderHierarchyNode child in tree.Children) { CollectEntities(child, entities); }
            }
            return entities;
        }

        private static void CollectEntities(SPProviderHierarchyNode node, List<PickerEntity> entities)
        {
            if (node.EntityData != null) { entities.AddRange(node.EntityData); }
            if (node.Children != null)
            {
                foreach (SPProviderHierarchyNode child in node.Children) { CollectEntities(child, entities); }
            }
        }

        protected void TestTrustAndContext(object sender, EventArgs e)
        {
            RunDiagnostic(LblPreflightResults, delegate ()
            {
                Uri context = TargetContext();
                SPClaimProviderDefinition definition = SPClaimProviderManager.Local.GetClaimProvider(Config.ClaimsProviderName);
                if (definition == null) { throw new InvalidOperationException("LDAPCPSE is not registered."); }
                Report(LblPreflightResults, "Registration: Type=" + definition.TypeName + "; Enabled=" + definition.IsEnabled
                    + "; Valid=" + definition.IsValid + "; Visible=" + definition.IsVisible + "; UsedByDefault=" + definition.IsUsedByDefault);
                if (!String.Equals(definition.TypeName, Config.TypeName, StringComparison.Ordinal))
                {
                    Report(LblPreflightResults, "WARNING: The registered type differs from the standard LDAPCPSE type; check whether this is an intentional customization.");
                }
                List<SPTrustedLoginProvider> trusts = SPSecurityTokenServiceManager.Local.TrustedLoginProviders
                    .Where(trust => String.Equals(trust.ClaimProviderName, Config.ClaimsProviderName, StringComparison.OrdinalIgnoreCase)).ToList();
                Report(LblPreflightResults, "Associated trusted issuers: " + trusts.Count + ". Exactly one is required by LDAPCPSE.");
                foreach (SPTrustedLoginProvider trust in trusts)
                {
                    Report(LblPreflightResults, "Trust: " + trust.Name + "; Identifier: " + trust.IdentityClaimTypeInformation.MappedClaimType);
                }
                SPWebApplication app = SPWebApplication.Lookup(context);
                if (app == null) { throw new InvalidOperationException("No SharePoint web application matches the target URL."); }
                Report(LblPreflightResults, "Target: " + context + "; Web application: " + app.DisplayName + "; Central Administration=" + app.IsAdministrationWebApplication);
                foreach (SPUrlZone zone in Enum.GetValues(typeof(SPUrlZone)))
                {
                    SPIisSettings iis;
                    if (!app.IisSettings.TryGetValue(zone, out iis)) { continue; }
                    Report(LblPreflightResults, "Zone " + zone + ": " + String.Join(", ", iis.ClaimsAuthenticationProviders
                        .Select(authentication => authentication.GetType().Name + " / " + authentication.ClaimProviderName)));
                }
                Report(LblPreflightResults, "LDAPCP context eligibility: " + Utils.IsClaimsProviderUsedInCurrentContext(context, Config.ClaimsProviderName)
                    + ". Central Administration is eligible by design; this alone does not validate the content site's trust.");
                ClaimsProviderSettings settings = SavedSettings();
                Report(LblPreflightResults, "Saved settings version=" + settings.Version + "; Augmentation=" + settings.EnableAugmentation
                    + "; ExactMatchOnly=" + settings.FilterExactMatchOnly + "; EnabledUsersOnly=" + settings.FilterEnabledUsersOnly
                    + "; SecurityGroupsOnly=" + settings.FilterSecurityGroupsOnly + "; MaxSearchResults=" + settings.MaxSearchResultsCount
                    + "; Timeout=" + settings.Timeout + " s; AlwaysResolveUserInput=" + settings.AlwaysResolveUserInput);
                for (int i = 0; i < settings.LdapConnections.Count; i++)
                {
                    DirectoryConnection connection = settings.LdapConnections[i];
                    Report(LblPreflightResults, "Connection " + (i + 1) + ": " + (connection.UseDefaultADConnection ? "computer domain / process identity" : connection.LdapPath)
                        + "; Authentication=" + connection.AuthenticationType + "; Augmentation=" + connection.EnableAugmentation
                        + "; AD helper=" + connection.GetGroupMembershipUsingDotNetHelpers + "; Filter=" + connection.CustomFilter);
                }
                Report(LblPreflightResults, "This is a read-only inventory. Disabled registration, a trust count other than one, or an ineligible target must be corrected before provider tests are meaningful.");
            });
        }

        protected void TestSearchResolveRoundTrip(object sender, EventArgs e)
        {
            RunDiagnostic(LblRoundTripResults, delegate ()
            {
                Uri context = TargetContext();
                DiagnosticProvider provider = LoadProvider(context);
                string input = RequiredText(TxtDiagnosticInput, "Search input");
                int limit = ReadNumber(TxtResultLimit, "Result limit", 1000);
                Report(LblRoundTripResults, "Uses saved configuration. Provider calls may log errors and return empty/partial results; inspect ULS before interpreting absence as a missing entry. Directory provenance is not exposed by the public Search API; use the result-exclusion test for per-directory details.");
                if (provider.Settings.AlwaysResolveUserInput || provider.Settings.ClaimTypes.Any(mapping => !String.IsNullOrEmpty(mapping.LeadingKeywordToBypassDirectory)))
                {
                    Report(LblRoundTripResults, "WARNING: Lookup-bypass settings are present. A resolved claim is not necessarily proof of an LDAP lookup.");
                }
                List<PickerEntity> found = SearchEntities(provider, context, input, limit).ToList();
                Report(LblRoundTripResults, "Search returned " + found.Count + " entities. Requested cap=" + limit
                    + "; Saved MaxSearchResultsCount=" + provider.Settings.MaxSearchResultsCount + ". Round trips are limited to the requested cap.");
                foreach (PickerEntity entity in found.Take(limit))
                {
                    try
                    {
                        Stopwatch timer = Stopwatch.StartNew();
                        PickerEntity[] resolved = provider.Resolve(context, new string[] { SPClaimEntityTypes.User, SPClaimEntityTypes.FormsRole }, entity.Claim);
                        int count = resolved == null ? 0 : resolved.Length;
                        bool sameClaim = count == 1 && ClaimDetails(resolved[0].Claim) == ClaimDetails(entity.Claim);
                        Report(LblRoundTripResults, ClaimDetails(entity.Claim) + " => Resolve=" + count + "; Same claim=" + sameClaim + "; " + timer.ElapsedMilliseconds + " ms.");
                        if (!sameClaim) { Report(LblRoundTripResults, "WARNING: Expected exactly one identical resolved claim. Zero may also indicate an internally logged failure."); }
                        if (resolved != null) { foreach (PickerEntity item in resolved) { Report(LblRoundTripResults, "Resolved: " + ClaimDetails(item.Claim)); } }
                    }
                    catch (Exception ex) { Report(LblRoundTripResults, "Resolve failed for " + ClaimDetails(entity.Claim) + ": " + DescribeError(ex)); }
                }
            });
        }

        protected void TestIdentifierConsistency(object sender, EventArgs e)
        {
            RunDiagnostic(LblIdentifierResults, delegate ()
            {
                Uri context = TargetContext();
                DiagnosticProvider provider = LoadProvider(context);
                ClaimTypeConfig mapping = provider.Settings.UserIdentifierClaimTypeConfig;
                string identifier = RequiredText(TxtUserIdentifier, "User identifier claim value");
                SPClaim claim = new SPClaim(mapping.ClaimType, identifier, mapping.ClaimValueType, provider.OriginalIssuerName);
                Report(LblIdentifierResults, "Trust identifier mapping: " + mapping.ClaimType + " <- " + mapping.DirectoryObjectClass + "." + mapping.DirectoryObjectAttribute
                    + "; Prefix=" + mapping.ClaimValueLeadingToken + ". Display name and search attributes need not be the identifier.");
                Report(LblIdentifierResults, "Expected: " + ClaimDetails(claim));
                PickerEntity[] resolved = provider.Resolve(context, new string[] { SPClaimEntityTypes.User }, claim);
                Report(LblIdentifierResults, "Identifier resolution returned " + (resolved == null ? 0 : resolved.Length)
                    + " result(s). Zero can also mean a logged provider failure; inspect ULS.");
                if (resolved != null) { foreach (PickerEntity entity in resolved) { Report(LblIdentifierResults, "Resolved: " + ClaimDetails(entity.Claim)); } }
                ForEachConnection(provider.Settings, LblIdentifierResults, delegate (DirectoryConnection connection)
                {
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (DirectoryEntry root = connection.GetDirectoryEntry())
                    using (DirectorySearcher searcher = MakeSearcher(root, IdentifierFilter(mapping, identifier), 2))
                    using (SearchResultCollection results = searcher.FindAll())
                    {
                        Report(LblIdentifierResults, "Raw identifier matches in this directory=" + results.Count + " (cap 2), using the configured prefix and identifier conversion.");
                        foreach (SearchResult result in results)
                        {
                            foreach (string attribute in new string[] { mapping.DirectoryObjectAttribute, "sAMAccountName", "userPrincipalName", "mail", "objectSid" }.Distinct(StringComparer.OrdinalIgnoreCase))
                            {
                                if (!result.Properties.Contains(attribute)) { Report(LblIdentifierResults, attribute + ": not returned (absent or unreadable)."); continue; }
                                foreach (object value in result.Properties[attribute])
                                {
                                    string converted = Utils.GetLdapValueAsString(value, attribute);
                                    byte[] bytes = value as byte[];
                                    Report(LblIdentifierResults, attribute + "=" + converted + (bytes == null ? "" : "; Base64=" + Convert.ToBase64String(bytes)));
                                }
                            }
                        }
                    }
                });
                });
                ClaimsPrincipal principal = Page.User as ClaimsPrincipal;
                List<Claim> current = principal == null ? new List<Claim>() : principal.Claims.Where(item => item.Type == mapping.ClaimType).ToList();
                if (current.Count == 0) { Report(LblIdentifierResults, "The request has no claim of the identifier type. This is expected for a different authentication method; no token consistency conclusion is possible."); }
                foreach (Claim item in current)
                {
                    Report(LblIdentifierResults, "Current request: Value=" + item.Value + "; Issuer=" + item.OriginalIssuer
                        + "; Value matches=" + String.Equals(item.Value, identifier, StringComparison.OrdinalIgnoreCase)
                        + "; Issuer matches=" + String.Equals(item.OriginalIssuer, claim.OriginalIssuer, StringComparison.OrdinalIgnoreCase)
                        + ". A difference is expected when testing another user or authentication method.");
                }
            });
        }

        protected void TestResultExclusion(object sender, EventArgs e)
        {
            RunDiagnostic(LblExclusionResults, delegate ()
            {
                Uri context = TargetContext();
                DiagnosticProvider provider = LoadProvider(context);
                ClaimsProviderSettings settings = (ClaimsProviderSettings)provider.Settings;
                string input = RequiredText(TxtDiagnosticInput, "Search input");
                string dn = RequiredText(TxtEntryDn, "Entry distinguished name");
                OperationContext operation = new OperationContext(settings, Yvand.LdapClaimsProvider.Configuration.OperationType.Search, input, null, context,
                    new string[] { SPClaimEntityTypes.User, SPClaimEntityTypes.FormsRole }, null, ReadNumber(TxtResultLimit, "Result limit", 1000));
                ForEachConnection(settings, LblExclusionResults, delegate (DirectoryConnection connection)
                {
                string filter = new DiagnosticEntityProvider(settings).GetFilter(operation, connection);
                Report(LblExclusionResults, "Directory filter: " + (connection.UseDefaultADConnection ? "computer domain" : connection.LdapPath)
                    + "; Actual configured search filter: " + filter);
                Report(LblExclusionResults, "This tests one entry against the configured server filter and the actual LDAPCP post-processing code. It does not evaluate cross-directory deduplication or prove the entry is inside the configured search base.");
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (DirectoryEntry root = connection.GetDirectoryEntry())
                    using (DirectoryEntry entry = connection.GetDirectoryEntry(EntryPath(root, dn)))
                    using (DirectorySearcher raw = MakeSearcher(entry, "(objectClass=*)", 1))
                    {
                        raw.SearchScope = SearchScope.Base;
                        using (SearchResultCollection results = raw.FindAll())
                        {
                            if (results.Count != 1) { throw new InvalidOperationException("The selected entry was not returned. Check DN, directory and read permissions."); }
                            SearchResult result = results[0];
                            string[] classes = result.Properties["objectClass"].Cast<object>().Select(Convert.ToString).ToArray();
                            Report(LblExclusionResults, "Entry objectClass: " + String.Join(", ", classes));
                            foreach (ClaimTypeConfig mapping in operation.CurrentClaimTypeConfigList)
                            {
                                string attribute = mapping.DirectoryObjectAttribute;
                                string value = PropertyText(result.Properties, attribute);
                                bool textMatches = operation.ExactSearch || !mapping.DirectoryObjectAttributeSupportsWildcard
                                    ? String.Equals(value, input, StringComparison.OrdinalIgnoreCase)
                                    : settings.AddWildcardAsPrefixOfInput ? value.IndexOf(input, StringComparison.OrdinalIgnoreCase) >= 0
                                    : value.StartsWith(input, StringComparison.OrdinalIgnoreCase);
                                ClaimTypeConfig identifierMapping = mapping.IsAdditionalLdapSearchAttribute
                                    ? (mapping.DirectoryObjectType == DirectoryObjectType.User ? settings.UserIdentifierClaimTypeConfig : settings.GroupIdentifierClaimTypeConfig) : mapping;
                                Report(LblExclusionResults, "Mapping " + mapping.DirectoryObjectClass + "." + attribute + ": Value=" + value
                                    + "; Class matches=" + classes.Contains(mapping.DirectoryObjectClass, StringComparer.OrdinalIgnoreCase)
                                    + "; Search attribute returned=" + result.Properties.Contains(attribute) + "; Nonempty=" + !String.IsNullOrWhiteSpace(value)
                                    + "; Input matches=" + textMatches
                                    + "; Identifier returned=" + (identifierMapping != null && result.Properties.Contains(identifierMapping.DirectoryObjectAttribute))
                                    + "; AdditionalFilter=" + mapping.DirectoryObjectAdditionalFilter);
                            }
                            using (DirectorySearcher configured = MakeSearcher(entry, filter, 1))
                            {
                                configured.SearchScope = SearchScope.Base;
                                using (SearchResultCollection matches = configured.FindAll())
                                {
                                    Report(LblExclusionResults, "Passes configured LDAP filter: " + (matches.Count == 1));
                                }
                            }
                            List<PickerEntity> processed = provider.ProcessResults(operation,
                                new List<LdapEntityProviderResult> { new LdapEntityProviderResult(result.Properties, connection) });
                            Report(LblExclusionResults, "Post-processing alone produces " + processed.Count + " entity(ies). Server-filter exclusion still takes precedence.");
                            foreach (PickerEntity entity in processed) { Report(LblExclusionResults, ClaimDetails(entity.Claim)); }
                            if (processed.Count == 0)
                            {
                                Report(LblExclusionResults, "Excluded during post-processing: compare objectClass, mapped/search attribute values, identifier presence, exact/prefix matching and domain prefixes above. LDAP cannot reliably distinguish absent attributes from attributes hidden by read permissions. Inspect Core ULS entries for further details.");
                            }
                        }
                    }
                });
                });
            });
        }

        protected void TestSearchCompleteness(object sender, EventArgs e)
        {
            RunDiagnostic(LblCompletenessResults, delegate ()
            {
                Uri context = TargetContext();
                string input = RequiredText(TxtDiagnosticInput, "Search input");
                int limit = ReadNumber(TxtResultLimit, "Result limit", 1000);
                HashSet<string> exactClaims = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                HashSet<string> prefixClaims = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (bool exact in new bool[] { true, false })
                {
                    ClaimsProviderSettings settings = SavedSettings();
                    settings.FilterExactMatchOnly = exact;
                    settings.AddWildcardAsPrefixOfInput = false;
                    settings.MaxSearchResultsCount = limit;
                    DiagnosticProvider provider = LoadProvider(context, settings);
                    Stopwatch timer = Stopwatch.StartNew();
                    List<PickerEntity> results = SearchEntities(provider, context, input, limit).ToList();
                    Report(LblCompletenessResults, (exact ? "Exact" : "Prefix") + " search: " + results.Count + " entities; " + timer.ElapsedMilliseconds
                        + " ms. Request-local cap=" + limit + ". Saved settings have not been changed.");
                    if (results.Count >= limit) { Report(LblCompletenessResults, "WARNING: Cap reached. More entries may match; absence is inconclusive."); }
                    foreach (PickerEntity entity in results.Take(limit))
                    {
                        string claim = ClaimDetails(entity.Claim);
                        (exact ? exactClaims : prefixClaims).Add(claim);
                        Report(LblCompletenessResults, claim);
                    }
                }
                foreach (string missing in exactClaims.Except(prefixClaims, StringComparer.OrdinalIgnoreCase))
                {
                    Report(LblCompletenessResults, "WARNING: Exact match missing from prefix results: " + missing);
                }
                Report(LblCompletenessResults, "LDAP limits apply before post-processing, so fewer displayed entities do not prove completeness. Internal provider errors can also produce empty/partial output; check ULS. Lookup-bypass settings, if configured, still apply.");
            });
        }

        protected void TestStagedConnection(object sender, EventArgs e)
        {
            RunDiagnostic(LblStagesResults, delegate ()
            {
                SPSecurity.RunWithElevatedPrivileges(delegate () { RunConnectionStages(LblStagesResults, true); });
            });
        }

        protected void TestServerEnvironment(object sender, EventArgs e)
        {
            RunDiagnostic(LblServerResults, delegate ()
            {
                Type providerType = typeof(Yvand.LdapClaimsProvider.LDAPCPSE);
                Report(LblServerResults, "Report from this server only: " + Environment.MachineName + "; CLR=" + Environment.Version
                    + "; 64-bit=" + Environment.Is64BitProcess + "; Loaded assembly=" + providerType.Assembly.FullName
                    + "; File version=" + FileVersionInfo.GetVersionInfo(providerType.Assembly.Location).FileVersion);
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
                    {
                        Report(LblServerResults, "Application-pool execution identity: " + identity.Name);
                    }
                });
                Report(LblServerResults, "Compare this report by opening the page on each WFE. DNS/TCP/TLS below use the custom server and authentication fields, without an LDAP password or reading saved connections. Machine/account names and internal endpoints still require redaction before sharing.");
                SPSecurity.RunWithElevatedPrivileges(delegate () { RunConnectionStages(LblServerResults, false); });
            });
        }

        private void RunConnectionStages(Literal output, bool includeLdap)
        {
            string server = RequiredText(TxtLdapServer, "LDAP server");
            System.DirectoryServices.AuthenticationTypes authentication = CustomAuthentication();
            bool ssl = (authentication & System.DirectoryServices.AuthenticationTypes.SecureSocketsLayer) != 0;
            Uri endpoint = ParseLdapEndpoint(server, ssl);
            int timeout = ReadNumber(TxtSearchTimeout, "Search timeout", 300) * 1000;
            string username = includeLdap ? RequiredText(TxtLdapUser, "LDAP username") : null;
            string filter = includeLdap ? RequiredText(TxtCustomFilter, "Custom LDAP filter") : null;
            if (includeLdap && String.IsNullOrEmpty(TxtLdapPassword.Text)) { throw new ArgumentException("Enter an LDAP password to test bind/search."); }
            Stopwatch stage = Stopwatch.StartNew();
            string stageName = "DNS resolution";
            try
            {
                Task<IPAddress[]> lookup = Dns.GetHostAddressesAsync(endpoint.DnsSafeHost);
                if (!lookup.Wait(timeout)) { throw new TimeoutException("DNS resolution timed out."); }
                Report(output, "DNS: " + endpoint.DnsSafeHost + " -> " + String.Join(", ", lookup.Result.Select(address => address.ToString())) + "; " + stage.ElapsedMilliseconds + " ms.");
                stage.Restart();
                stageName = "TCP connection";
                using (TcpClient client = new TcpClient())
                {
                    Task connect = client.ConnectAsync(endpoint.DnsSafeHost, endpoint.Port);
                    if (!connect.Wait(timeout)) { throw new TimeoutException("TCP connection timed out."); }
                    Report(output, "TCP: " + client.Client.RemoteEndPoint + "; " + stage.ElapsedMilliseconds + " ms.");
                    if (ssl)
                    {
                        stage.Restart();
                        stageName = "TLS/certificate validation";
                        using (SslStream tls = new SslStream(client.GetStream(), false))
                        {
                            Task handshake = tls.AuthenticateAsClientAsync(endpoint.DnsSafeHost, new X509CertificateCollection(), SslProtocols.None, true);
                            if (!handshake.Wait(timeout)) { throw new TimeoutException("TLS handshake timed out."); }
                            using (X509Certificate2 certificate = new X509Certificate2(tls.RemoteCertificate))
                            {
                                Report(output, "TLS validated using OS certificate validation and revocation checking: Protocol=" + tls.SslProtocol
                                    + "; Certificate subject=" + certificate.Subject + "; Issuer=" + certificate.Issuer
                                    + "; Thumbprint=" + certificate.Thumbprint + "; Expires UTC=" + certificate.NotAfter.ToUniversalTime().ToString("o")
                                    + "; " + stage.ElapsedMilliseconds + " ms.");
                            }
                        }
                    }
                    else
                    {
                        Report(output, "TLS certificate validation skipped: SecureSocketsLayer is not selected. Secure/Signing are not LDAPS. No TLS or plaintext fallback was attempted.");
                    }
                }
                if (!includeLdap) { return; }
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    stage.Restart();
                    stageName = "LDAP bind";
                    using (DirectoryEntry root = new DirectoryEntry(LdapPath(endpoint, TxtLdapBase.Text.Trim()), username, TxtLdapPassword.Text, authentication))
                    {
                        object native = root.NativeObject;
                        Report(output, "LDAP bind completed; " + stage.ElapsedMilliseconds + " ms. Authentication=" + authentication);
                        stage.Restart();
                        stageName = "LDAP search";
                        using (DirectorySearcher searcher = MakeSearcher(root, filter, 1))
                        {
                            searcher.PropertiesToLoad.Add("distinguishedName");
                            using (SearchResultCollection results = searcher.FindAll())
                            {
                                Report(output, "LDAP search completed: " + results.Count + " result(s), capped at 1; " + stage.ElapsedMilliseconds
                                    + " ms. Zero confirms the query completed, not that an entry exists. Referrals/domain discovery may contact other endpoints.");
                            }
                        }
                    }
                });
            }
            catch (Exception ex)
            {
                Report(output, stageName + " FAILED after " + stage.ElapsedMilliseconds + " ms. Later stages were not run.");
                throw new InvalidOperationException(stageName + " failed. Check this server's DNS, network, certificate trust, credentials and LDAP policy as appropriate.", ex);
            }
        }

        private static Uri ParseLdapEndpoint(string server, bool ssl)
        {
            Uri endpoint;
            if (server.IndexOfAny(new char[] { '/', '\\', '?', '#', '@' }) >= 0
                || !Uri.TryCreate("ldap://" + server, UriKind.Absolute, out endpoint)
                || String.IsNullOrEmpty(endpoint.Host) || endpoint.Port == 0)
            {
                throw new ArgumentException("LDAP server must be a hostname or host:port without a scheme, credentials, or search base.");
            }
            bool explicitPort = server.StartsWith("[", StringComparison.Ordinal)
                ? server.IndexOf("]:", StringComparison.Ordinal) >= 0 : server.IndexOf(':') >= 0;
            return new UriBuilder("ldap", endpoint.Host, explicitPort ? endpoint.Port : (ssl ? 636 : 389)).Uri;
        }

        protected void TestAugmentationComparison(object sender, EventArgs e)
        {
            RunDiagnostic(LblAugmentationResults, delegate ()
            {
                DiagnosticProvider provider = LoadProvider(TargetContext());
                ClaimTypeConfig userMapping = provider.Settings.UserIdentifierClaimTypeConfig;
                ClaimTypeConfig groupMapping = provider.Settings.GroupIdentifierClaimTypeConfig;
                if (groupMapping == null) { throw new InvalidOperationException("No group identifier mapping is configured."); }
                string identifier = RequiredText(TxtUserIdentifier, "User identifier claim value");
                int limit = ReadNumber(TxtResultLimit, "Group/result limit", 1000);
                ForEachConnection(provider.Settings, LblAugmentationResults, delegate (DirectoryConnection connection)
                {
                Report(LblAugmentationResults, "Uses this saved connection and claim mappings. Global augmentation=" + provider.Settings.EnableAugmentation
                    + "; Connection augmentation=" + connection.EnableAugmentation + "; Configured AD helper=" + connection.GetGroupMembershipUsingDotNetHelpers
                    + ". Both raw methods are deliberately tested even if augmentation is disabled. Neither refreshes SharePoint tokens.");
                SPSecurity.RunWithElevatedPrivileges(delegate ()
                {
                    using (DirectoryEntry root = connection.GetDirectoryEntry())
                    using (DirectorySearcher searcher = MakeSearcher(root, IdentifierFilter(userMapping, identifier), 2))
                    using (SearchResultCollection users = searcher.FindAll())
                    {
                        if (users.Count != 1) { throw new InvalidOperationException("Expected exactly one user in this directory; found " + users.Count + " (cap 2). Supply the exact configured identifier."); }
                        string dn = PropertyText(users[0].Properties, "distinguishedName");
                        if (String.IsNullOrEmpty(dn))
                        {
                            dn = users[0].Path.Substring(ConnectionPrefix(users[0].Path).Length);
                        }
                        if (String.IsNullOrEmpty(dn)) { throw new InvalidOperationException("The user's distinguished name could not be determined."); }
                        if (connection.GroupMembershipLdapAttributes == null || connection.GroupMembershipLdapAttributes.Length == 0)
                        {
                            throw new InvalidOperationException("No LDAP group-membership attributes are configured for this connection.");
                        }
                        Report(LblAugmentationResults, "User DN=" + dn + "; Group identifier=" + groupMapping.DirectoryObjectAttribute
                            + "; Membership attributes=" + String.Join(", ", connection.GroupMembershipLdapAttributes)
                            + ". Missing membership attributes can mean no links or insufficient read permissions; LDAP cannot distinguish these reliably.");
                        HashSet<string> adGroups = null;
                        HashSet<string> ldapGroups = null;
                        Stopwatch timer = Stopwatch.StartNew();
                        try
                        {
                            adGroups = ReadAuthorizationGroups(connection, root, dn, groupMapping, provider.OriginalIssuerName, limit);
                            Report(LblAugmentationResults, "AD authorization groups completed in " + timer.ElapsedMilliseconds + " ms.");
                            foreach (string value in adGroups) { Report(LblAugmentationResults, "AD: " + value); }
                        }
                        catch (Exception ex) { Report(LblAugmentationResults, "AD authorization groups FAILED after " + timer.ElapsedMilliseconds + " ms (not supported by all LDAP directories): " + DescribeError(ex)); }
                        timer.Restart();
                        try
                        {
                            ldapGroups = ReadLdapMembership(connection, root, users[0].Properties, groupMapping, provider.OriginalIssuerName, limit, LblAugmentationResults);
                            Report(LblAugmentationResults, "LDAP membership traversal completed in " + timer.ElapsedMilliseconds + " ms.");
                            foreach (string value in ldapGroups) { Report(LblAugmentationResults, "LDAP: " + value); }
                        }
                        catch (Exception ex) { Report(LblAugmentationResults, "LDAP membership traversal FAILED after " + timer.ElapsedMilliseconds + " ms: " + DescribeError(ex)); }
                        if (adGroups != null && ldapGroups != null)
                        {
                            foreach (string value in adGroups.Except(ldapGroups, StringComparer.OrdinalIgnoreCase)) { Report(LblAugmentationResults, "Only AD: " + value); }
                            foreach (string value in ldapGroups.Except(adGroups, StringComparer.OrdinalIgnoreCase)) { Report(LblAugmentationResults, "Only LDAP: " + value); }
                            Report(LblAugmentationResults, "Differences can be expected: AD returns security/authorization groups, including the primary group, while LDAP follows configured membership links. These raw probes do not reproduce all provider filtering or cross-directory behavior.");
                        }
                        else { Report(LblAugmentationResults, "Comparison is INCOMPLETE because a method failed or reached a limit. No group-absence conclusion is possible."); }
                        string expected = TxtExpectedGroup.Text.Trim();
                        if (expected.Length > 0)
                        {
                            SPClaim expectedClaim = new SPClaim(groupMapping.ClaimType, expected, groupMapping.ClaimValueType, provider.OriginalIssuerName);
                            string details = ClaimDetails(expectedClaim);
                            Report(LblAugmentationResults, "Expected final group claim: " + details + "; AD=" + (adGroups == null ? "unknown" : adGroups.Contains(details).ToString())
                                + "; LDAP=" + (ldapGroups == null ? "unknown" : ldapGroups.Contains(details).ToString()));
                        }
                    }
                });
                });
            });
        }

        private HashSet<string> ReadAuthorizationGroups(DirectoryConnection connection, DirectoryEntry root, string userDn, ClaimTypeConfig mapping, string issuer, int limit)
        {
            ContextOptions options = 0;
            System.DirectoryServices.AuthenticationTypes authentication = root.AuthenticationType;
            if ((authentication & System.DirectoryServices.AuthenticationTypes.Anonymous) == 0)
            {
                options = (authentication & System.DirectoryServices.AuthenticationTypes.Secure) != 0 ? ContextOptions.Negotiate : ContextOptions.SimpleBind;
            }
            if ((authentication & System.DirectoryServices.AuthenticationTypes.SecureSocketsLayer) != 0) { options |= ContextOptions.SecureSocketLayer; }
            if ((authentication & System.DirectoryServices.AuthenticationTypes.Signing) != 0) { options |= ContextOptions.Signing; }
            if ((authentication & System.DirectoryServices.AuthenticationTypes.Sealing) != 0) { options |= ContextOptions.Sealing; }
            if ((authentication & System.DirectoryServices.AuthenticationTypes.ServerBind) != 0) { options |= ContextOptions.ServerBind; }
            Report(LblAugmentationResults, "AD effective ContextOptions=" + options + "; LDAP AuthenticationTypes=" + authentication
                + ". AccountManagement calls have no reliable per-operation timeout; this probe can exceed the search timeout.");
            string domain, fqdn;
            Utils.GetDomainInformation(userDn, out domain, out fqdn);
            using (PrincipalContext context = connection.UseDefaultADConnection
                ? new PrincipalContext(ContextType.Domain, fqdn, connection.DomaindistinguishedName, options)
                : new PrincipalContext(ContextType.Domain, fqdn, connection.DomaindistinguishedName, options, connection.Username, connection.Password))
            using (UserPrincipal user = UserPrincipal.FindByIdentity(context, System.DirectoryServices.AccountManagement.IdentityType.DistinguishedName, userDn))
            {
                if (user == null) { throw new InvalidOperationException("AD AccountManagement could not find the user by distinguished name."); }
                using (PrincipalSearchResult<Principal> groups = user.GetAuthorizationGroups())
                {
                    HashSet<string> values = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                    int count = 0;
                    foreach (Principal group in groups)
                    {
                        using (group)
                        {
                            if (++count > limit) { throw new InvalidOperationException("AD group limit reached; increase the result limit. Partial results are not a completed comparison."); }
                            using (DirectoryEntry entry = (DirectoryEntry)group.GetUnderlyingObject())
                            {
                                PropertyValueCollection property = entry.Properties[mapping.DirectoryObjectAttribute];
                                if (property.Count == 0) { throw new InvalidOperationException("Group identifier attribute is missing: " + group.DistinguishedName); }
                                values.Add(GroupClaim(mapping, Utils.GetLdapValueAsString(property[0], mapping.DirectoryObjectAttribute), group.DistinguishedName, issuer));
                            }
                        }
                    }
                    return values;
                }
            }
        }

        private HashSet<string> ReadLdapMembership(DirectoryConnection connection, DirectoryEntry root, ResultPropertyCollection user,
            ClaimTypeConfig mapping, string issuer, int limit, Literal output)
        {
            HashSet<string> visited = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            HashSet<string> values = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            Queue<KeyValuePair<string, string>> queue = new Queue<KeyValuePair<string, string>>();
            EnqueueMembership(user, connection.GroupMembershipLdapAttributes, "user", queue);
            while (queue.Count > 0)
            {
                KeyValuePair<string, string> item = queue.Dequeue();
                if (!visited.Add(item.Key)) { continue; }
                if (visited.Count > limit) { throw new InvalidOperationException("LDAP traversal node limit reached; increase the result limit. No fixed nesting-depth limit was applied."); }
                using (DirectoryEntry entry = connection.GetDirectoryEntry(EntryPath(root, item.Key)))
                using (DirectorySearcher searcher = MakeSearcher(entry, "(objectClass=*)", 1))
                {
                    searcher.SearchScope = SearchScope.Base;
                    using (SearchResultCollection results = searcher.FindAll())
                    {
                        if (results.Count != 1) { throw new InvalidOperationException("Membership group could not be read: " + item.Key); }
                        string value = PropertyText(results[0].Properties, mapping.DirectoryObjectAttribute);
                        if (String.IsNullOrEmpty(value)) { throw new InvalidOperationException("Group identifier missing or unreadable: " + item.Key); }
                        values.Add(GroupClaim(mapping, value, item.Key, issuer));
                        string path = item.Value + " -> " + item.Key;
                        Report(output, "Membership path: " + path);
                        EnqueueMembership(results[0].Properties, connection.GroupMembershipLdapAttributes, path, queue);
                    }
                }
            }
            return values;
        }

        private static void EnqueueMembership(ResultPropertyCollection properties, string[] attributes, string path, Queue<KeyValuePair<string, string>> queue)
        {
            foreach (string name in properties.PropertyNames)
            {
                if (attributes.Any(attribute => name.StartsWith(attribute + ";range=", StringComparison.OrdinalIgnoreCase)))
                {
                    throw new InvalidOperationException("LDAP returned ranged membership values. This standalone traversal does not retrieve ranges; the result would be incomplete.");
                }
            }
            foreach (string attribute in attributes)
            {
                if (!properties.Contains(attribute)) { continue; }
                foreach (object value in properties[attribute]) { queue.Enqueue(new KeyValuePair<string, string>(Convert.ToString(value), path)); }
                return;
            }
        }

        private static string GroupClaim(ClaimTypeConfig mapping, string value, string dn, string issuer)
        {
            if (String.IsNullOrWhiteSpace(value)) { throw new InvalidOperationException("The mapped group identifier is empty or has an unsupported value type: " + dn); }
            string domain, fqdn;
            Utils.GetDomainInformation(dn, out domain, out fqdn);
            string prefix = mapping.ClaimValueLeadingToken ?? String.Empty;
            value = prefix.Replace(ClaimsProviderConstants.LDAPCPCONFIG_TOKENDOMAINNAME, domain)
                .Replace(ClaimsProviderConstants.LDAPCPCONFIG_TOKENDOMAINFQDN, fqdn) + value;
            return ClaimDetails(new SPClaim(mapping.ClaimType, value, mapping.ClaimValueType, issuer));
        }

        private static string PropertyText(ResultPropertyCollection properties, string attribute)
        {
            return properties.Contains(attribute) && properties[attribute].Count > 0
                ? Utils.GetLdapValueAsString(properties[attribute][0], attribute) : String.Empty;
        }

        private static string IdentifierFilter(ClaimTypeConfig mapping, string identifier)
        {
            string prefix = mapping.ClaimValueLeadingToken;
            if (!String.IsNullOrEmpty(prefix))
            {
                if (prefix.Contains("{domain}") || prefix.Contains("{fqdn}")) { identifier = Utils.GetAccountFromFullAccountName(identifier); }
                else if (identifier.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) { identifier = identifier.Substring(prefix.Length); }
            }
            string value = EscapeFilter(identifier);
            if (String.Equals(mapping.DirectoryObjectAttribute, "objectSid", StringComparison.OrdinalIgnoreCase))
            {
                SecurityIdentifier sid = new SecurityIdentifier(identifier);
                byte[] binary = new byte[sid.BinaryLength];
                sid.GetBinaryForm(binary, 0);
                value = String.Concat(binary.Select(item => "\\" + item.ToString("x2")));
            }
            return "(&(objectClass=" + EscapeFilter(mapping.DirectoryObjectClass) + ")(" + mapping.DirectoryObjectAttribute + "=" + value + "))";
        }

        private static string EscapeFilter(string value)
        {
            return value.Replace("\\", "\\5c").Replace("*", "\\2a").Replace("(", "\\28").Replace(")", "\\29").Replace("\0", "\\00");
        }

        private DirectorySearcher MakeSearcher(DirectoryEntry root, string filter, int limit)
        {
            int timeout = ReadNumber(TxtSearchTimeout, "Search timeout", 300);
            return new DirectorySearcher(root, filter)
            {
                SizeLimit = limit,
                ClientTimeout = TimeSpan.FromSeconds(timeout),
                ServerTimeLimit = TimeSpan.FromSeconds(timeout)
            };
        }

        private static string EntryPath(DirectoryEntry root, string dn)
        {
            Uri uri;
            if (Uri.TryCreate(root.Path, UriKind.Absolute, out uri) && !String.IsNullOrEmpty(uri.Host) && uri.Host.IndexOf('=') < 0)
            {
                return ConnectionPrefix(root.Path) + dn;
            }
            return "LDAP://" + root.Options.GetCurrentServerName() + "/" + dn;
        }

        private static string ConnectionPrefix(string path)
        {
            Uri uri;
            if (!Uri.TryCreate(path, UriKind.Absolute, out uri) || String.IsNullOrEmpty(uri.Host))
            {
                throw new ArgumentException("Cannot determine LDAP server from directory path: " + path);
            }
            int slash = path.IndexOf('/', path.IndexOf("://", StringComparison.Ordinal) + 3);
            return slash < 0 ? path + "/" : path.Substring(0, slash + 1);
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
            AggregateException aggregate = error as AggregateException;
            if (aggregate != null)
            {
                message += " -> " + String.Join("; ", aggregate.Flatten().InnerExceptions.Select(DescribeError));
            }
            else if (error.InnerException != null)
            {
                message += " -> " + DescribeError(error.InnerException);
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
        It uses inline C# and standard ASPX controls only: no code-behind, custom client scripts or third-party libraries.
        Raw connection and server tests are independent of saved LDAPCP settings. The separately labeled provider diagnostics read
        the saved configuration but never change it. All tests run only when you select their buttons.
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

    <h2>Shared search limits</h2>
    <p>
        Raw LDAP and network probes use these limits. Provider search/resolve calls retain the saved LDAPCP timeout and result policy,
        shown by the preflight; the round-trip test validates at most this many returned claims. The completeness test explicitly
        overrides the result cap in memory only. The augmentation comparison uses the entry limit as its group/traversal bound;
        AD AccountManagement operations do not support this search timeout.
    </p>
    <p>
        <asp:Label ID="LblResultLimit" runat="server" AssociatedControlID="TxtResultLimit" Text="Maximum entries (1-1000):" />
        <asp:TextBox ID="TxtResultLimit" runat="server" Text="50" Columns="6" />
        <asp:Label ID="LblSearchTimeout" runat="server" AssociatedControlID="TxtSearchTimeout" Text="Search timeout in seconds (1-300):" />
        <asp:TextBox ID="TxtSearchTimeout" runat="server" Text="15" Columns="6" />
    </p>

    <h2>LDAP result properties (tests 1 and 2)</h2>
    <p>
        Only the comma-separated attributes below are requested and displayed for raw LDAP results.
        Customize this list for users or groups; for example, add <code>mail</code> for users or <code>groupType, memberOf</code> for groups.
        Attributes absent from an entry or hidden by read permissions have no values to display. Binary values are displayed as Base64.
        Enter at least one attribute; leaving this field empty does not request all properties. Other diagnostics retain their purpose-specific attributes and claims.
    </p>
    <p>
        <asp:Label ID="LblPropertiesToLoad" runat="server" AssociatedControlID="TxtPropertiesToLoad" Text="LDAP result properties:" /><br />
        <asp:TextBox ID="TxtPropertiesToLoad" runat="server" Text="userPrincipalName, sAMAccountName, distinguishedName, cn" Columns="90" />
    </p>

    <h2>1. Test the default LDAP connection</h2>
    <p>
        Discovers the computer's Active Directory domain with <code>Domain.GetComputerDomain()</code>, opens its directory entry,
        and searches using the filter below. No explicit credentials are supplied: the test runs under the
        application-pool identity, as LDAPCP does. It displays the selected LDAP result properties above.
        A computer that is not joined to an Active Directory domain cannot use this test.
    </p>
    <p>
        <asp:Label ID="LblDefaultFilter" runat="server" AssociatedControlID="TxtDefaultFilter" Text="Default LDAP filter:" />
        <asp:TextBox ID="TxtDefaultFilter" runat="server" Text="(&amp;(objectClass=user)(|(sAMAccountName=yvand)(cn=yvand)))" Columns="90" />
    </p>
    <asp:Button ID="BtnDefaultConnection" runat="server" Text="Test default LDAP connection" OnClick="TestDefaultConnection" CausesValidation="false" />
    <asp:Literal ID="LblDefaultResults" runat="server" />

    <h2>2. Test a custom LDAP / LDAPS connection</h2>
    <p>
        Uses the connection details below. Enter authentication flags as comma-separated, case-sensitive
        <code>System.DirectoryServices.AuthenticationTypes</code> names, for example <code>Secure, Signing</code>.
        To test LDAPS, select <strong>Use LDAPS</strong> below, enter the server's certificate-matching DNS name and your credentials,
        then run this test. LDAPS adds <code>SecureSocketsLayer</code> and defaults to port 636; LDAP defaults to 389.
        An explicit port (for example <code>contoso.local:1636</code>) is preserved. The certificate must be valid and trusted by this server.
        There is no plaintext fallback. You can also specify <code>SecureSocketsLayer</code> in the authentication flags.
        For separate TLS/certificate, bind and search results, run test 3 with the same inputs.
        Results use the shared LDAP result properties above. The base DN may be empty to use the server's default naming context.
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
        <asp:CheckBox ID="ChkUseLdaps" runat="server" Text="Use LDAPS (TLS; default port 636)" />
    </p>
    <p>
        Connection path: <code><asp:Literal ID="LblConnectionPath" runat="server" Text="Run test 2 to display the actual LDAP path." /></code><br />
        The path is updated when test 2 is submitted, not while editing inputs.
        ADSI uses the <code>LDAP://</code> prefix even for LDAPS; TLS is enabled by the authentication flags, not the prefix.
        Credentials are supplied separately and are never included in the displayed path.
    </p>
    <p>
        <asp:Label ID="LblCustomFilter" runat="server" AssociatedControlID="TxtCustomFilter" Text="Custom LDAP filter:" /><br />
        <asp:TextBox ID="TxtCustomFilter" runat="server" Text="(&amp;(objectClass=user)(|(sAMAccountName=yvand*)(cn=yvand*)))" Columns="90" />
    </p>
    <p>
        <asp:Label ID="LblLdapPassword" runat="server" AssociatedControlID="TxtLdapPassword" Text="LDAP password (not saved):" />
        <asp:TextBox ID="TxtLdapPassword" runat="server" TextMode="Password" EnableViewState="false" autocomplete="off" />
        <asp:Button ID="BtnCustomConnection" runat="server" Text="Test custom LDAP / LDAPS connection" OnClick="TestCustomConnection" CausesValidation="false" />
    </p>
    </asp:Panel>
    <asp:Literal ID="LblCustomResults" runat="server" />
    <p>
        Each search uses the maximum entries and client/server search timeout entered above (50 entries and 15 seconds by default).
        Domain discovery and LDAP binding can take longer. A successful search with zero results confirms connectivity, not that the requested user exists.
        Success here does not validate LDAPCP's saved filters, mappings, trust association or group augmentation.
        Central Administration may use a different application-pool account from your content web application.
    </p>

    <h2>3. Staged connection diagnosis (independent of saved settings)</h2>
    <p>
        Uses the custom server, base DN, authentication, filter and password above. Tests DNS, TCP, TLS/certificate validation
        (when SecureSocketsLayer is selected), LDAP bind and a one-entry search separately. Stops at the failed stage.
        Certificate validation is never bypassed. No plaintext fallback is attempted. Search limits do not bound every AD/ADSI operation.
    </p>
    <asp:Button ID="BtnStages" runat="server" Text="Test connection stages" OnClick="TestStagedConnection" CausesValidation="false" />
    <asp:Literal ID="LblStagesResults" runat="server" />

    <h2>4. Server/environment comparison (independent of saved settings)</h2>
    <p>
        Reports this server's loaded LDAPCP assembly and application-pool identity, then tests DNS/TCP and optional TLS
        using the custom server and authentication fields above. No LDAP password is needed. It does not contact other SharePoint servers.
        Open the page on each WFE to compare results; load balancing may otherwise send repeated requests to the same server.
        Redact machine names, identities and endpoints before sharing reports.
    </p>
    <asp:Button ID="BtnServerReport" runat="server" Text="Report this server's environment" OnClick="TestServerEnvironment" CausesValidation="false" />
    <asp:Literal ID="LblServerResults" runat="server" />

    <h2>Saved-configuration diagnostics: shared inputs</h2>
    <p>
        Tests 5-10 below <strong>use the saved LDAPCP configuration</strong>, not the custom LDAP credentials above.
        They do not update configuration or clear caches. The current request must have permission to read the farm settings;
        insufficient access is reported rather than bypassed. Identifier, exclusion and augmentation tests automatically check each saved connection, with separately labeled results and errors. Limits apply per connection, so multiple directories can increase total runtime.
        Provider initialization can itself contact saved LDAP connections. Actual provider calls may log failures and return
        empty or partial results: inspect the LDAPCPSE ULS logs before interpreting a missing result.
    </p>
    <p>
        <asp:Label ID="LblTargetUrl" runat="server" AssociatedControlID="TxtTargetUrl" Text="Target SharePoint site URL:" /><br />
        <asp:TextBox ID="TxtTargetUrl" runat="server" Columns="90" />
    </p>
    <p>
        <asp:Label ID="LblDiagnosticInput" runat="server" AssociatedControlID="TxtDiagnosticInput" Text="Search input (plain text, not an LDAP filter):" /><br />
        <asp:TextBox ID="TxtDiagnosticInput" runat="server" Text="yvand" Columns="60" />
    </p>
    <p>
        <asp:Label ID="LblUserIdentifier" runat="server" AssociatedControlID="TxtUserIdentifier" Text="Exact user identifier claim value (for identifier and augmentation tests):" /><br />
        <asp:TextBox ID="TxtUserIdentifier" runat="server" Columns="90" />
    </p>
    <p>
        <asp:Label ID="LblEntryDn" runat="server" AssociatedControlID="TxtEntryDn" Text="Entry distinguished name (result-exclusion test):" /><br />
        <asp:TextBox ID="TxtEntryDn" runat="server" Columns="90" />
    </p>
    <p>
        <asp:Label ID="LblExpectedGroup" runat="server" AssociatedControlID="TxtExpectedGroup" Text="Expected final group claim value, including any domain prefix (optional):" /><br />
        <asp:TextBox ID="TxtExpectedGroup" runat="server" Columns="90" />
    </p>

    <h2>5. Trust and site-context preflight</h2>
    <p>Inventories registration, trust associations, identifier type, target web application zones, saved filters and numbered LDAP connections. Run this first.</p>
    <asp:Button ID="BtnPreflight" runat="server" Text="Check trust and context" OnClick="TestTrustAndContext" CausesValidation="false" />
    <asp:Literal ID="LblPreflightResults" runat="server" />

    <h2>6. Search and resolve round trip</h2>
    <p>Searches with the saved provider settings, then resolves returned claims individually. Reports claim types, values, issuers, counts and timing. Unexpected zero/multiple results or changed claims need investigation.</p>
    <asp:Button ID="BtnRoundTrip" runat="server" Text="Test search and resolution" OnClick="TestSearchResolveRoundTrip" CausesValidation="false" />
    <asp:Literal ID="LblRoundTripResults" runat="server" />

    <h2>7. Identifier and claim consistency</h2>
    <p>Compares the trust's identifier mapping, the supplied exact claim, resolution results and relevant LDAP attributes on each saved connection. SID output includes readable and raw forms. Current-request claims are comparable only when testing the same user and authentication method.</p>
    <asp:Button ID="BtnIdentifier" runat="server" Text="Check identifier consistency" OnClick="TestIdentifierConsistency" CausesValidation="false" />
    <asp:Literal ID="LblIdentifierResults" runat="server" />

    <h2>8. Why was this LDAP result excluded?</h2>
    <p>Checks the supplied entry DN on each saved connection (directories where it cannot be read report an error), evaluates the real configured LDAP filter on that entry, and runs LDAPCP's actual post-processing. Shows mapped attributes and filters. This single-entry probe does not test search-base containment or cross-directory deduplication.</p>
    <asp:Button ID="BtnExclusion" runat="server" Text="Inspect result exclusion" OnClick="TestResultExclusion" CausesValidation="false" />
    <asp:Literal ID="LblExclusionResults" runat="server" />

    <h2>9. Group augmentation comparison</h2>
    <p>
        Uses each saved directory and the user/group mappings to compare AD authorization groups with recursive LDAP membership links,
        independently of the configured augmentation switches. Both are raw diagnostic probes, not a complete reproduction of a SharePoint sign-in.
        Shows effective AD authentication options, final group claims, membership paths, differences and an optional expected group.
        The result limit also bounds enumeration/traversal; visited groups prevent cycles, with no arbitrary nesting-depth limit.
        AD AccountManagement calls can exceed the search timeout. AD-only features may fail on non-AD directories.
    </p>
    <asp:Button ID="BtnAugmentation" runat="server" Text="Compare group augmentation methods" OnClick="TestAugmentationComparison" CausesValidation="false" />
    <asp:Literal ID="LblAugmentationResults" runat="server" />
    <p>
        <strong>Token-cache limitation:</strong> fresh group membership does not prove that an existing sign-in token or SharePoint's
        cached non-interactive token has refreshed. &quot;Check Permissions&quot; may use cached membership without contacting LDAPCP.
        This page does not delete users, clear tokens or alter session lifetime.
    </p>

    <h2>10. Search completeness</h2>
    <p>Runs exact and prefix searches using request-local copies of the saved settings and the shared result cap. Shows returned claims and cap warnings. Server limits, filtering and internally logged errors mean that fewer displayed results do not prove completeness. No saved search settings are changed.</p>
    <asp:Button ID="BtnCompleteness" runat="server" Text="Compare exact and prefix searches" OnClick="TestSearchCompleteness" CausesValidation="false" />
    <asp:Literal ID="LblCompletenessResults" runat="server" />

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
