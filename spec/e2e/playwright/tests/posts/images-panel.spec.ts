import path from "path";
import { test, expect } from "@playwright/test";
import { login } from "../../helpers/auth.helper";
import { app } from "../../support/on-rails";

const TEST_PASSWORD = "TestPass123!";
const TITLE = "Riverweeds on the rocks";
const ALT = "A hen's egg on a white background";
const IMAGE = path.resolve( __dirname, "../../../../fixtures/files/egg.jpg" );
const IMAGE_UPDATE = /\/post_images\/\d+\.json/;

let admin: Record<string, unknown>;

test.beforeAll( async () => {
  await app( "enable_feature_flag", { key: "blog_v2" } );
  admin = await app( "make_admin", { password: TEST_PASSWORD } ) as Record<string, unknown>;
} );

test.describe( "images panel on the blog post form", () => {
  test( "saves cover alt text typed just before clicking Publish", async ( { page } ) => {
    await login( page, admin.email as string, TEST_PASSWORD );
    await page.goto( "/blog/new" );
    await page.locator( "#post_title" ).fill( TITLE );
    await page.locator( "#post_body" ).fill( "<p>Riverweeds cling to rocks in rapids.</p>" );

    await page.locator( "#post-images-panel-files" ).setInputFiles( IMAGE );
    const row = page.locator( ".post-images-panel__row" );
    await row.getByRole( "button", { name: "Use as cover" } ).click();

    // Hold the alt text save back, so the post can only publish if the form waits for it
    await page.route( IMAGE_UPDATE, async route => {
      await new Promise( resolve => { setTimeout( resolve, 1000 ); } );
      await route.continue();
    } );
    await row.getByLabel( "Alt text" ).fill( ALT );
    await page.locator( "form.post_form input[type='submit'][value='Publish']" ).click();

    await expect( page.getByText( "Post published!" ) ).toBeVisible();
    await expect( page.locator( "#post-title" ) ).toHaveText( TITLE );
    await expect( page.locator( ".post-article__hero img" ) ).toHaveAttribute( "alt", ALT );
  } );
} );
