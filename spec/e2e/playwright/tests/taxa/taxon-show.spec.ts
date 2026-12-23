import { test } from "@playwright/test";
import { app, appMake } from "../../support/on-rails";
import { login } from "../../helpers/auth.helper";
import { expectNoMissingGlyphs } from "../../helpers/glyph.helper";

const CURATOR_PASSWORD = "TestPass123!";

test.describe( "Taxon page", () => {
  let taxon: Record<string, unknown>;
  let curator: Record<string, unknown>;

  test.beforeAll( async () => {
    taxon = await appMake( "create", "taxon", { rank: "species" } );
    await app( "stub_node_api", {
      path: `/taxa/${taxon.id}`,
      body: {
        results: [{
          id: taxon.id,
          name: taxon.name,
          rank: "species",
          rank_level: 10,
          is_active: true,
          flag_counts: { resolved: 1, unresolved: 1 }
        }]
      }
    } );
    // A curator with the interaction privilege sees every item in the Curation menu.
    curator = await app( "make_curator", { password: CURATOR_PASSWORD } ) as Record<string, unknown>;
    await app( "grant_privilege", { user_id: curator.id, privilege: "interaction" } );
  } );

  test( "renders every icon glyph", async ( { page } ) => {
    await login( page, curator.email as string, CURATOR_PASSWORD );
    await page.goto( `/taxa/${taxon.id}` );
    await page.locator( "#curation-dropdown" ).waitFor();

    await expectNoMissingGlyphs( page );
  } );
} );
