import { test, expect, Page } from "@playwright/test";
import { login } from "../../helpers/auth.helper";
import { app, appMake } from "../../support/on-rails";
import { expectNoHorizontalOverflow } from "../../helpers/overflow.helper";
import { VIEWPORTS } from "../../../shared/breakpoints";

const TEST_PASSWORD = "TestPass123!";

async function createUserWithNotifications(
  counts: { comments: number; identifications: number }
): Promise<string> {
  const user = await appMake( "create", "user", { password: TEST_PASSWORD } );
  await app( "create_notifications", { user_id: user.id, ...counts } );
  return user.email as string;
}

async function signInWithNotifications(
  page: Page,
  counts: { comments: number; identifications: number }
): Promise<void> {
  await login( page, await createUserWithNotifications( counts ), TEST_PASSWORD );
}

const categoryTabs = ( page: Page ) => page.getByRole( "navigation", { name: "Notification categories" } );

test.beforeAll( async () => {
  await app( "enable_feature_flag", { key: "notifications_page" } );
} );

test.describe( "notifications page layout", () => {
  let email: string;

  test.beforeAll( async () => {
    email = await createUserWithNotifications( { comments: 2, identifications: 1 } );
  } );

  test.beforeEach( async ( { page } ) => {
    await login( page, email, TEST_PASSWORD );
  } );

  expectNoHorizontalOverflow( "/users/notifications", {
    waitForSelector: ".notifications-page__list"
  } );
} );

test.describe( "notifications page", () => {
  test.beforeEach( async ( { page } ) => {
    await page.setViewportSize( VIEWPORTS.xl );
  } );

  test( "the header dropdown links to the page", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 1, identifications: 0 } );
    await page.goto( "/observations" );
    await page.locator( "#header #updatesnav .dropdown" ).first().click();
    await page.getByRole( "link", { name: "View all notifications »" } ).click();
    await expect( page ).toHaveURL( /\/users\/notifications/ );
    await expect( page.getByRole( "heading", { level: 1, name: "Notifications" } ) ).toBeVisible();
  } );

  test( "the dashboard links to the page", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 0, identifications: 0 } );
    await page.goto( "/home" );
    await page.locator( ".dashboard_tab_row" ).getByRole( "link", { name: "Notifications" } ).click();
    await expect( page ).toHaveURL( /\/users\/notifications/ );
  } );

  test( "the empty message uses the site font", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 0, identifications: 0 } );
    await page.goto( "/users/notifications" );
    await expect( page.locator( ".notifications-page__empty" ) ).toHaveCSS( "font-family", /Lato/ );
  } );

  test( "paginates 25 per page", async ( { page } ) => {
    test.setTimeout( 60_000 );
    await signInWithNotifications( page, { comments: 26, identifications: 0 } );
    await page.goto( "/users/notifications" );
    await expect( page.locator( ".notification-row" ) ).toHaveCount( 25 );
    await page.locator( ".notifications-page__pagination" ).getByRole( "link", { name: /Next/ } ).click();
    await expect( page.locator( ".notification-row" ) ).toHaveCount( 1 );
  } );

  test( "usernames are bold", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 1, identifications: 0 } );
    await page.goto( "/users/notifications" );
    const username = page.locator( ".notification-row__text strong" ).first();
    await expect( username ).toBeVisible();
    await expect( username ).toHaveCSS( "font-weight", "700" );
  } );

  test( "category tabs filter the list and mark the current tab", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 2, identifications: 1 } );
    await page.goto( "/users/notifications" );
    const tabs = categoryTabs( page );
    await expect( tabs.getByRole( "link", { name: /^All/ } ) ).toHaveAttribute( "aria-current", "page" );
    await expect( tabs.getByRole( "link", { name: /^All/ } ) ).toContainText( "3" );
    await expect( page.locator( ".notification-row.unread" ) ).toHaveCount( 3 );

    await tabs.getByRole( "link", { name: /^My observations/ } ).click();
    await expect( page ).toHaveURL( /category=my_observations/ );
    await expect( tabs.getByRole( "link", { name: /^My observations/ } ) ).toHaveAttribute( "aria-current", "page" );
    await expect( page.locator( ".notification-row" ) ).toHaveCount( 1 );

    await tabs.getByRole( "link", { name: /^Others/ } ).click();
    await expect( page.locator( ".notification-row" ) ).toHaveCount( 0 );
    await expect( page.getByRole( "button", { name: "Mark all others’ observations as read" } ) ).toBeDisabled();
  } );

  test( "mark all as read confirms, then clears only that tab", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 2, identifications: 1 } );
    await page.goto( "/users/notifications?category=my_observations" );
    await expect( page.locator( ".notification-row.unread" ) ).toHaveCount( 1 );

    const markButton = page.getByRole( "button", { name: "Mark all my observations as read" } );
    const dialog = page.getByRole( "dialog", { name: "Mark all my observations as read" } );
    await markButton.click();
    await expect( dialog ).toBeVisible();
    await dialog.getByRole( "button", { name: "Cancel" } ).click();
    await expect( dialog ).toBeHidden();

    await markButton.click();
    await dialog.getByRole( "button", { name: "Mark 1 notification on my observations as read" } ).click();
    await expect( page ).toHaveURL( /category=my_observations/ );
    await expect( page.locator( ".notification-row" ) ).toHaveCount( 1 );
    await expect( page.locator( ".notification-row.unread" ) ).toHaveCount( 0 );
    await expect( markButton ).toBeDisabled();
    await expect( categoryTabs( page ).getByRole( "link", { name: /^Conversations/ } ) ).toContainText( "2" );
  } );

  test( "mark all as read on the All tab clears every tab and the header badge", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 2, identifications: 1 } );
    await page.goto( "/users/notifications" );
    await expect( page.locator( "#header" ) ).toHaveAttribute( "data-updates-count", "3" );

    await page.getByRole( "button", { name: "Mark all as read" } ).click();
    await page.getByRole( "dialog", { name: "Mark all notifications as read" } )
      .getByRole( "button", { name: "Mark 3 notifications as read" } ).click();

    await expect( page.locator( ".notification-row" ) ).toHaveCount( 3 );
    await expect( page.locator( ".notification-row.unread" ) ).toHaveCount( 0 );
    await expect( page.locator( ".notifications-page__count" ) ).toHaveCount( 0 );
    await expect( page.locator( "#header" ) ).toHaveAttribute( "data-updates-count", "0" );
  } );
} );

test.describe( "notifications page on a phone", () => {
  test.use( { viewport: VIEWPORTS.xxs, hasTouch: true, isMobile: true } );

  test( "header actions wrap below the title and stay at the end", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 0, identifications: 0 } );
    await page.goto( "/users/notifications?category=others_observations" );
    const box = ( selector: string ) => page.locator( selector ).evaluate( el => {
      const { top, bottom, right } = el.getBoundingClientRect();
      return { top, bottom, right };
    } );
    const header = await box( ".notifications-page__header" );
    const title = await box( ".notifications-page__title" );
    const actions = await box( ".notifications-page__actions" );
    expect( actions.top ).toBeGreaterThanOrEqual( title.bottom );
    expect( actions.right ).toBeCloseTo( header.right, 0 );
  } );

  test( "tabs scroll sideways edge to edge, fading until the end is reached", async ( { page } ) => {
    await signInWithNotifications( page, { comments: 1, identifications: 1 } );
    await page.goto( "/users/notifications" );
    const tabs = categoryTabs( page );
    const metrics = await tabs.evaluate( el => ( {
      scrolls: el.scrollWidth > el.clientWidth,
      width: el.getBoundingClientRect().width,
      viewport: document.documentElement.clientWidth
    } ) );
    expect( metrics.scrolls ).toBe( true );
    expect( metrics.width ).toBe( metrics.viewport );
    await expect( tabs ).toHaveCSS( "scrollbar-width", "none" );
    await expect( tabs ).toHaveCSS( "--side-scroll-fade", "96px" );
    await tabs.evaluate( el => el.scrollTo( { left: el.scrollWidth } ) );
    await expect( tabs ).toHaveCSS( "--side-scroll-fade", "0px" );
  } );
} );
