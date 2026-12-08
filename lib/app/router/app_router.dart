import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/account/presentation/account_page.dart';
import '../not_found_page.dart';
import '../../features/account/presentation/addresses_page.dart';
import '../../features/auth/presentation/forgot_password_page.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/presentation/reset_password_page.dart';
import '../../features/auth/presentation/signup_page.dart';
import '../../features/cart/presentation/cart_page.dart';
import '../../features/cart/presentation/checkout_page.dart';
import '../../features/cart/presentation/checkout_thankyou_page.dart';
import '../../features/chat/presentation/chat_inbox_page.dart';
import '../../features/chat/presentation/chat_thread_page.dart';
import '../../features/chat/repository/models/chat_models.dart';
import '../../features/content/presentation/support_page.dart';
import '../../features/content/presentation/terms_page.dart';
import '../../features/content/presentation/tutorial_page.dart';
import '../../features/expansions/presentation/card_detail_page.dart';
import '../../features/expansions/presentation/pack_detail_page.dart';
import '../../features/home/presentation/home_page.dart';
import '../../features/market/presentation/custom_listing_page.dart';
import '../../features/market/presentation/market_page.dart';
import '../../features/market/presentation/bid_listing_page.dart';
import '../../features/market/presentation/store_card_listing_page.dart';
import '../../features/market/presentation/store_detail_page.dart';
import '../../features/moderation/presentation/blocked_users_page.dart';
import '../../features/notifications/presentation/notifications_page.dart';
import '../../features/referral/presentation/referral_page.dart';
import '../../features/referral/presentation/referral_pack_page.dart';
import '../../features/orders/presentation/dispute_detail_page.dart';
import '../../features/orders/presentation/order_detail_page.dart';
import '../../features/orders/presentation/order_dispute_page.dart';
import '../../features/orders/presentation/orders_page.dart';
import '../../features/portfolio/presentation/deck_detail_page.dart';
import '../../features/portfolio/presentation/deck_page.dart';
import '../../features/portfolio/presentation/inventory_page.dart';
import '../../features/portfolio/presentation/list_detail_page.dart';
import '../../features/portfolio/presentation/lists_page.dart';
import '../../features/portfolio/presentation/portfolio_page.dart';
import '../../features/proposals/presentation/card_proposals_page.dart';
import '../../features/proposals/presentation/my_proposals_page.dart';
import '../../features/proposals/presentation/offers_page.dart';
import '../../features/proposals/presentation/proposals_page.dart';
import '../../features/proposals/repository/models/proposal_card_group.dart';
import '../../features/scanner/presentation/scanner_page.dart';
import '../../features/search/presentation/advanced_search_page.dart';
import '../../features/search/presentation/pick_tcg_page.dart';
import '../../features/search/presentation/search_results_page.dart';
import '../../features/seller/presentation/seller_dashboard_page.dart';
import '../../features/seller/presentation/store_setup/store_setup_page.dart';
import '../../features/seller/presentation/custom_listing_form_page.dart';
import '../../features/seller/presentation/seller_listing_offers_page.dart';
import '../../features/seller/presentation/seller_order_detail_page.dart';
import '../../features/seller/presentation/seller_orders_page.dart';
import '../../features/seller/presentation/seller_couriers_page.dart';
import '../../features/seller/presentation/seller_products_page.dart';
import '../../features/seller/presentation/seller_store_page.dart';
import '../../features/seller/presentation/seller_store_profile_page.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../../features/user/presentation/following_page.dart';
import '../../features/user/presentation/user_profile_page.dart';
import '../../features/user/presentation/users_search_page.dart';
import '../../features/wallet/presentation/wallet_page.dart';
import '../app_shell.dart';
import '../../features/onboarding/presentation/intro/intro_page.dart';
import '../../features/onboarding/usecase/intro_flag.dart';
import 'go_router_refresh_stream.dart';
import 'routes.dart';
import '../../features/seller/repository/models/seller_listing.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// Five-branch shell route mirroring `MobileBottomNav`'s buyer tabs
/// (Beranda/Ekspansi/Koleksi/Market/Akun), plus the rest of the
/// buyer-facing surface (search, auth, cart, orders, chat, proposals,
/// wallet, notifications, settings, users, decks/lists, static content) as
/// full-screen routes pushed above the shell — mirroring how these routes
/// hide `MobileBottomNav` on the web (`HIDDEN_PREFIXES` / `/orders/*`).
final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: Routes.home,
  refreshListenable: GoRouterRefreshStream(
    Supabase.instance.client.auth.onAuthStateChange,
  ),
  // A location with no page: a friendly page, not go_router's exception.
  errorBuilder: (_, __) => const NotFoundPage(),
  redirect: (context, state) {
    // A link through the app's own scheme (an invite,
    // `id.pokepedia.app://r/<code>`, or the login callback) is acted on by
    // the link handlers; the router only needs somewhere to stand.
    if (state.uri.scheme == 'id.pokepedia.app') return Routes.home;
    final loggedIn = Supabase.instance.client.auth.currentSession != null;
    final loggingIn =
        state.matchedLocation == Routes.login ||
        state.matchedLocation == Routes.signup;
    if (loggedIn && loggingIn) return Routes.account;
    final intro = introRedirect(
      loggedIn: loggedIn,
      introDone: IntroFlag.done.value,
      location: state.matchedLocation,
    );
    if (intro != null) return intro;
    return null;
  },
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) =>
          AppShell(navigationShell: shell, state: state),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(path: Routes.home, builder: (_, __) => const HomePage()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            // First, so it is the branch's initial location: the Pencarian
            // tab opens here (see AppShell), and a tile goes on to search.
            GoRoute(
              path: Routes.pickTcg,
              builder: (_, __) => const PickTcgPage(),
            ),
            GoRoute(
              path: Routes.search,
              // `?q=` arrives from the results page's filter button, which
              // hands the form the query already typed.
              builder: (_, state) => AdvancedSearchPage(
                initialQuery: state.uri.queryParameters['q'],
              ),
              routes: [
                // An expansion is a view of Pencarian, not a page above it:
                // pushed on the branch's navigator, it slides in under the
                // shell's nav pill instead of bringing a copy of the pill
                // along with it.
                GoRoute(
                  path: 'expansions/:packSlug',
                  builder: (_, state) => PackDetailPage(
                    packSlug: state.pathParameters['packSlug']!,
                  ),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: Routes.portfolio,
              builder: (_, __) => const PortfolioPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: Routes.market,
              builder: (_, state) => MarketPage(
                initialQuery: state.uri.queryParameters['q'],
                initialTab: state.uri.queryParameters['tab'],
              ),
              routes: [
                GoRoute(
                  path: ':handle',
                  // Defaulted rather than asserted: a caller that builds
                  // `/market/` from an empty handle would otherwise take the
                  // app down with a null check. An empty handle resolves to
                  // no store, which the page already renders as "Toko tidak
                  // ditemukan".
                  parentNavigatorKey: rootNavigatorKey,
                  builder: (_, state) => StoreDetailPage(
                    handle: state.pathParameters['handle'] ?? '',
                  ),
                  routes: [
                    GoRoute(
                      path: 'card/:cardId',
                      parentNavigatorKey: rootNavigatorKey,
                      builder: (_, state) => StoreCardListingPage(
                        storeSlug: state.pathParameters['handle'] ?? '',
                        cardId:
                            int.tryParse(
                              state.pathParameters['cardId'] ?? '',
                            ) ??
                            0,
                      ),
                    ),
                    GoRoute(
                      path: 'listing/:slug',
                      parentNavigatorKey: rootNavigatorKey,
                      builder: (_, state) => CustomListingPage(
                        storeSlug: state.pathParameters['handle'] ?? '',
                        listingSlug: state.pathParameters['slug'] ?? '',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        // Jual. A branch rather than a pushed page now that it is a tab: the
        // dashboard guards itself — signed out and not-yet-a-seller each land
        // on their own empty state — so nothing here has to.
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: Routes.seller,
              builder: (_, __) => const SellerDashboardPage(),
              routes: [
                // Inside the branch, so the nav pill stays put: Kelola
                // Listing is somewhere a seller works, not a detour off the
                // dashboard, and losing the tabs on arrival made getting
                // back out a Back button instead of a destination.
                GoRoute(
                  path: 'products',
                  builder: (_, state) => SellerProductsPage(
                    initialBucket: switch (state.uri.queryParameters['tab']) {
                      'active' => SellerListingBucket.active,
                      'inactive' => SellerListingBucket.inactive,
                      'archived' => SellerListingBucket.archived,
                      'draft' => SellerListingBucket.draft,
                      'preferences' => SellerListingBucket.preferences,
                      // An unknown tab leaves the page as it was rather than
                      // guessing — a typo in a link should not silently move
                      // the seller somewhere.
                      _ => null,
                    },
                    initialOffersFilter:
                        state.uri.queryParameters['offers'] == '1',
                  ),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: Routes.account,
              builder: (_, __) => const AccountPage(),
            ),
          ],
        ),
      ],
    ),

    // The expansions browser is part of Pencarian now, so the bare path has
    // nowhere of its own to land — but everything below it still does.
    // `/expansions/:packSlug` is what a notification, a chat card and every
    // saved link point at, and those must keep resolving.
    GoRoute(path: Routes.expansions, redirect: (_, __) => Routes.search),
    //
    // The pack page itself lives in the Pencarian branch now, so the bare
    // pack path redirects there. The card below stays a full-screen page; a
    // route redirect runs for every route in the match, hence the segment
    // count, which keeps `/expansions/<slug>/<cardId>` where it is.
    GoRoute(
      path: '${Routes.expansions}/:packSlug',
      redirect: (_, state) => state.uri.pathSegments.length == 2
          ? Routes.packDetail(state.pathParameters['packSlug']!)
          : null,
      builder: (_, state) =>
          PackDetailPage(packSlug: state.pathParameters['packSlug']!),
      routes: [
        GoRoute(
          path: ':cardId',
          builder: (_, state) {
            final cardId = int.tryParse(state.pathParameters['cardId']!);
            return cardId == null
                ? const NotFoundPage()
                : CardDetailPage(
                    packSlug: state.pathParameters['packSlug']!,
                    cardId: cardId,
                  );
          },
        ),
      ],
    ),

    // Full results for one query, from the search bar's "Cari semua" row.
    GoRoute(
      path: '/search',
      builder: (_, state) =>
          SearchResultsPage(query: state.uri.queryParameters['q'] ?? ''),
    ),

    // Card scanner (opened from AppTopBar's scan button).
    GoRoute(path: Routes.scan, builder: (_, __) => const ScannerPage()),
    GoRoute(path: Routes.openStore, builder: (_, __) => const StoreSetupPage()),

    // Auth.
    //
    // The App Link the confirmation email carries. Tapping it opens the app
    // with `https://www.pokepedia.id/auth/confirm?token_hash=...` as the
    // location, and go_router matches on the path — so without this route
    // the first thing a new account ever saw was "Page Not Found" over a
    // GoException, while the token was redeemed perfectly well behind it.
    //
    // Nothing is built: `AuthLinkHandler` is already redeeming the token off
    // the same link through `app_links`, and this only answers "where is the
    // user standing while that happens". Home, because the session arrives a
    // moment later and the auth listener drives whatever comes next —
    // onboarding for a fresh account, the account page for a returning one.
    GoRoute(path: Routes.authConfirm, redirect: (_, __) => Routes.home),
    // An invite link (`/r/<code>`): `AuthLinkHandler` keeps the code for
    // onboarding off the same link, and the app shell opens signup for a
    // guest. Home is only where the user stands meanwhile.
    GoRoute(path: '/r/:code', redirect: (_, __) => Routes.home),
    GoRoute(path: Routes.welcome, builder: (_, __) => const IntroPage()),
    GoRoute(path: Routes.login, builder: (_, __) => const LoginPage()),
    GoRoute(path: Routes.signup, builder: (_, __) => const SignupPage()),
    GoRoute(
      path: Routes.forgotPassword,
      builder: (_, __) => const ForgotPasswordPage(),
    ),
    GoRoute(
      path: Routes.resetPassword,
      builder: (_, __) => const ResetPasswordPage(),
    ),

    // Commerce.
    GoRoute(
      path: '/bid/:slug',
      builder: (_, state) =>
          BidListingPage(slug: state.pathParameters['slug'] ?? ''),
    ),
    GoRoute(path: Routes.cart, builder: (_, __) => const CartPage()),
    // Review, delivery address and promo code are native; the page itself
    // pushes the WebView for courier choice and payment, which need the
    // Biteship and Xendit secrets plus `service_role` RPCs. A card payment's
    // `/cart/checkout/success` redirect happens inside that WebView, which is
    // why the route below is only ever reached by a saldo checkout — that one
    // never opens a WebView at all.
    GoRoute(path: Routes.checkout, builder: (_, __) => const CheckoutPage()),
    GoRoute(
      path: Routes.checkoutSuccess,
      builder: (_, state) => CheckoutThankYouPage(
        cardCount: int.tryParse(state.uri.queryParameters['cards'] ?? '') ?? 0,
        totalAmount:
            int.tryParse(state.uri.queryParameters['total'] ?? '') ?? 0,
        koinAmount: int.tryParse(state.uri.queryParameters['koin'] ?? '') ?? 0,
      ),
    ),
    GoRoute(
      path: Routes.orders,
      builder: (_, __) => const OrdersPage(),
      routes: [
        GoRoute(
          path: ':slug',
          builder: (_, state) =>
              OrderDetailPage(slug: state.pathParameters['slug']!),
          routes: [
            GoRoute(
              path: 'dispute',
              builder: (_, state) => DisputeDetailPage.forOrder(
                orderSlug: state.pathParameters['slug']!,
              ),
            ),
            GoRoute(
              path: 'open-dispute',
              builder: (_, state) =>
                  OrderDisputePage(slug: state.pathParameters['slug']!),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/disputes/:slug',
      builder: (_, state) =>
          DisputeDetailPage(disputeSlug: state.pathParameters['slug']!),
    ),
    GoRoute(path: Routes.offers, builder: (_, __) => const OffersPage()),
    GoRoute(
      path: Routes.myProposals,
      builder: (_, __) => const MyProposalsPage(),
    ),
    GoRoute(
      path: '/proposals/card/:cardId',
      builder: (_, state) => CardProposalsPage(
        cardId: int.tryParse(state.pathParameters['cardId'] ?? '') ?? 0,
      ),
    ),
    GoRoute(
      path: Routes.proposals,
      builder: (_, state) => ProposalsPage(
        initialFilter: switch (state.uri.queryParameters['filter']) {
          'perlu_aksi' => ProposalFeedFilter.needsAction,
          'menunggu' => ProposalFeedFilter.waiting,
          'diterima' => ProposalFeedFilter.accepted,
          'selesai' => ProposalFeedFilter.done,
          _ => ProposalFeedFilter.all,
        },
      ),
    ),
    GoRoute(path: Routes.wallet, builder: (_, __) => const WalletPage()),
    GoRoute(
      path: Routes.referral,
      builder: (_, __) => const ReferralPage(),
      routes: [
        GoRoute(
          path: 'pack/:id',
          builder: (_, state) =>
              ReferralPackPage(packId: state.pathParameters['id'] ?? ''),
        ),
      ],
    ),

    // Seller. The dashboard is the Jual tab and lives in the shell above;
    // the rest stay pushed pages.
    // `/seller/products` itself is a branch route above; its offers page
    // stays a pushed leaf.
    GoRoute(
      path: Routes.sellerProducts,
      redirect: (_, __) => null,
      routes: [
        GoRoute(
          path: 'offers/:slug',
          builder: (_, state) => SellerListingOffersPage(
            listingSlug: state.pathParameters['slug'] ?? '',
          ),
        ),
        // `new` before `:slug`, which would otherwise take it as a slug.
        GoRoute(
          path: 'custom/new',
          builder: (_, __) => const CustomListingFormPage(),
        ),
        GoRoute(
          path: 'custom/:slug',
          builder: (_, state) =>
              CustomListingFormPage(slug: state.pathParameters['slug']),
        ),
      ],
    ),
    GoRoute(
      path: Routes.sellerPerformance,
      builder: (_, __) => const SellerPerformancePage(),
    ),
    GoRoute(
      path: Routes.sellerOrders,
      builder: (_, state) =>
          SellerOrdersPage(initialFilter: state.uri.queryParameters['filter']),
      routes: [
        GoRoute(
          path: ':slug',
          builder: (_, state) => SellerOrderDetailPage(
            orderSlug: state.pathParameters['slug'] ?? '',
          ),
        ),
      ],
    ),
    GoRoute(
      path: Routes.sellerStore,
      builder: (_, __) => const SellerStorePage(),
    ),
    GoRoute(
      path: Routes.sellerStoreProfile,
      builder: (_, __) => const SellerStoreProfilePage(),
    ),
    GoRoute(
      path: Routes.sellerCouriers,
      builder: (_, __) => const SellerCouriersPage(),
    ),

    // Social / account.
    GoRoute(
      path: Routes.chat,
      builder: (_, __) => const ChatInboxPage(),
      routes: [
        // Declared before `:slug` so it isn't matched as a room slug.
        GoRoute(
          path: 'new',
          builder: (_, state) =>
              ChatThreadPage(target: state.extra as ChatTarget?),
        ),
        GoRoute(
          path: ':slug',
          // `extra` is a bare title from most callers, and the full target
          // from a listing — which carries the card to pin.
          builder: (_, state) {
            final extra = state.extra;
            final target = extra is ChatTarget ? extra : null;
            return ChatThreadPage(
              slug: state.pathParameters['slug']!,
              titleHint: target?.title ?? (extra is String ? extra : null),
              seedContext: target?.listingContext,
              listingId:
                  target?.listingId ??
                  int.tryParse(state.uri.queryParameters['listing'] ?? ''),
            );
          },
        ),
      ],
    ),
    GoRoute(
      path: Routes.notifications,
      builder: (_, __) => const NotificationsPage(),
    ),
    GoRoute(path: Routes.settings, builder: (_, __) => const SettingsPage()),
    GoRoute(path: Routes.addresses, builder: (_, __) => const AddressesPage()),
    GoRoute(
      path: Routes.blockedUsers,
      builder: (_, __) => const BlockedUsersPage(),
    ),
    GoRoute(
      path: Routes.accountFollowing,
      builder: (_, __) => const FollowingPage(),
    ),
    GoRoute(path: Routes.users, builder: (_, __) => const UsersSearchPage()),
    GoRoute(
      path: '/user/:username',
      builder: (_, state) =>
          UserProfilePage(username: state.pathParameters['username']!),
    ),
    GoRoute(path: Routes.decks, builder: (_, __) => const DeckPage()),
    GoRoute(path: Routes.inventory, builder: (_, __) => const InventoryPage()),
    GoRoute(
      path: '/portfolio/deck/:id',
      builder: (_, state) =>
          DeckDetailPage(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: Routes.lists,
      builder: (_, __) => const ListsPage(),
      routes: [
        GoRoute(
          path: ':id',
          builder: (_, state) =>
              ListDetailPage(listId: state.pathParameters['id']!),
        ),
      ],
    ),

    // Content.
    GoRoute(path: Routes.support, builder: (_, __) => const SupportPage()),
    GoRoute(path: Routes.tutorial, builder: (_, __) => const TutorialPage()),
    GoRoute(
      path: '/terms/:slug',
      builder: (_, state) => TermsPage(slug: state.pathParameters['slug']!),
    ),
  ],
);
