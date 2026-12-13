# Changelog

## [0.2.0](https://github.com/vgerber/settler-island/compare/v0.1.0...v0.2.0) (2026-12-13)


### Features

* Let a guest turn into a Keycloak account and keep their games ([ccc8275](https://github.com/vgerber/settler-island/commit/ccc827585fb5510a6cce57b3c2b5fdb5ee2e450a))
* Let guests sign out ([f5d9e06](https://github.com/vgerber/settler-island/commit/f5d9e063feccbf4f24e604058ead6faa12c5e728))
* Let players turn the menu island by dragging ([15110ca](https://github.com/vgerber/settler-island/commit/15110ca02ca39c174a649f8352fc986bd421db36))
* Merge the 5-6 seat, island map and tide expansions ([1b84a3d](https://github.com/vgerber/settler-island/commit/1b84a3dfcfe167ec5a13905324420787bb0b0342))
* Offer guest play beside the account sign-in ([de803ab](https://github.com/vgerber/settler-island/commit/de803ab855d481d8989caca86e804ba36a738055))
* Show the chosen game's board behind the create form and the lobby room ([51f0df8](https://github.com/vgerber/settler-island/commit/51f0df854183937642a48ea68848085901667bbf))


### Bug Fixes

* Brighten the switch's on track ([e368aa8](https://github.com/vgerber/settler-island/commit/e368aa8a031adee9c8165e162bfad20b40d9584b))
* Centre the close cross on the plate face ([c7fa515](https://github.com/vgerber/settler-island/commit/c7fa51532f861022414cb3255804b53b954e46c3))
* Count a lobby's leave before the next registry command ([91d8b38](https://github.com/vgerber/settler-island/commit/91d8b3844e15cbd3d184ba147af138e6f827dbc1))
* Draw the slider grabber, chevrons and close cross as vector textures ([d92aaae](https://github.com/vgerber/settler-island/commit/d92aaaee202bcc1caf12252dde757e62efac95e6))
* Draw the switches as vector textures so they stay smooth when the window scales ([55ff478](https://github.com/vgerber/settler-island/commit/55ff47845fc322a32e1be0984dd7d810deb7079c))
* End a lobby call when the lobby closes with the command still queued ([295372a](https://github.com/vgerber/settler-island/commit/295372a36f18af5114301e80da39bfb049a03903))
* Fit the menu backdrop island in the free area at every angle ([52b0beb](https://github.com/vgerber/settler-island/commit/52b0bebaf4cd710eb22443c158e43fa5967fead1))
* Give nobody the harbour master while tied seats overtake its holder ([a4e9e95](https://github.com/vgerber/settler-island/commit/a4e9e95113e90cf4678805fe61dca1960b5c1588))
* Keep Envoy off a road that ends at its owner's watchfire ([da49fa8](https://github.com/vgerber/settler-island/commit/da49fa86ae5ccb7a8b9f210124f98f72b4a0817f))
* Keep ships on the water beside the shore and off a harbour pier ([41c5cb8](https://github.com/vgerber/settler-island/commit/41c5cb8cec2e4021b20684528d95fe38322c1899))
* Keep the notice clear of open panels ([fb65b50](https://github.com/vgerber/settler-island/commit/fb65b50942a2f58cba19ae5051cef0791491690a))
* Let presses on empty menu screens reach the island behind them ([61f75e6](https://github.com/vgerber/settler-island/commit/61f75e6e6aabcaa70e76289d0168feb059ab7283))
* Place a kept landmark claim on the city freed when another landmark is taken over ([00fb642](https://github.com/vgerber/settler-island/commit/00fb6428eccfe832abada662625e5ff5ab7a0bfd))
* Put the status text and the clock on one baseline ([a8ec6a1](https://github.com/vgerber/settler-island/commit/a8ec6a156e80b00ed5921ca1b5b49c84dcbf362e))
* Return a ship stranded on land by charting the mist to its owner's supply ([df22932](https://github.com/vgerber/settler-island/commit/df22932dca51d21ee61169822bb430d547d2a9a9))
* Stand the robber and the Pedlar clear of the mountain and the tile props ([e363c97](https://github.com/vgerber/settler-island/commit/e363c976624d9a6d4214ddceddeb552b3bb45bc5))
* Stop roads and ships from continuing past an enemy watchfire like a rival building ([b495fac](https://github.com/vgerber/settler-island/commit/b495fac4498110ed3c9d7d4d50f1551fbb0f61ed))
* Take the harbour master from a seat whose flooded port city leaves it below three port points ([7a19944](https://github.com/vgerber/settler-island/commit/7a19944fd94a163d8f4206611c59f73a37a8d7f9))
* Write resource and commodity names capitalised everywhere in the HUD ([cb44871](https://github.com/vgerber/settler-island/commit/cb4487116d623b081ac884be48bcfe8589106c04))


### Refactoring

* Share the move checker's game loop and rule helpers ([4fdd94b](https://github.com/vgerber/settler-island/commit/4fdd94b6ddfe4039b9071c03d02f1fb92b2a0fe7))
* Take the button sizes from one named set ([1898107](https://github.com/vgerber/settler-island/commit/1898107cef6283fb6d921bd83c0934a6ad4ba33a))


### Documentation

* Describe the engine's progress cards, watchfire displacement and harbour master tie ([416fe33](https://github.com/vgerber/settler-island/commit/416fe33bef0a680b8dbbd87a683a1a056c32c001))
* Record the closed HUD findings ([3deabe1](https://github.com/vgerber/settler-island/commit/3deabe1cdfe5227df4417424fc7f0ce3b400fe28))
* Record the deploy state and the dice popup and Sapper decisions ([4db6024](https://github.com/vgerber/settler-island/commit/4db6024ef1a7b32cc08fdd0cdeedab2627ee8c8e))


### Tests

* Check displaced watchfires against the corners their owner's roads reach ([3bafb10](https://github.com/vgerber/settler-island/commit/3bafb10b2e14719be5387079f038b3177a7ee72d))
* Check every move of ship, tide and progress card games ([95ef5d3](https://github.com/vgerber/settler-island/commit/95ef5d37c28f5c18bf657c46c99b9f8c2c960d66))
* Cover signing out of and dragging the lobby room ([bbfd56f](https://github.com/vgerber/settler-island/commit/bbfd56f4055cf652f8dbdee8f4b8e0adca38cf6c))
* Let a slow test client take a resync and wait out a loaded restart ([c86672c](https://github.com/vgerber/settler-island/commit/c86672c5d98a0cfbb4f45500f95204435e3eb7da))
* Show the harbour master going by seat order when tied seats overtake it ([47b9f38](https://github.com/vgerber/settler-island/commit/47b9f381306874ee5218f271f1345e4ebd369819))


### Miscellaneous

* Update serde_json for RUSTSEC-2026-0649 ([f245637](https://github.com/vgerber/settler-island/commit/f2456374fbda917472b409accaa4f442eef58c94))

## 0.1.0 (2026-12-05)


### Features

* Add Jade and Glacier as the seat colours for seats five and six ([4a2c957](https://github.com/vgerber/settler-island/commit/4a2c957cfe0cc7f0102fafc27585d337f87e06c5))
* Add lobby rule options to game settings, records, views, the protocol and both stores ([da6cee7](https://github.com/vgerber/settler-island/commit/da6cee7951637496317561d0d1a0526b5526e145))
* Add lobby table row, status and scroll bar styles to the theme ([bbd0d3c](https://github.com/vgerber/settler-island/commit/bbd0d3cb6f67c8a088e4881de08b5cc5ee2fef5d))
* Add rule option switches, lobby rule lines, deck count and harbour master award to the client ([e8f7945](https://github.com/vgerber/settler-island/commit/e8f7945ec3230d6a580f48eeb3348417502038a1))
* Add the harbour master award for three port points ([6607fde](https://github.com/vgerber/settler-island/commit/6607fde3c44874abae3f408fc82a6b09874efd95))
* Add the newcomer shelter rule to robber moves and steals ([d5955b5](https://github.com/vgerber/settler-island/commit/d5955b51374050565f1114da206691ca5e49e271))
* Allow five and six seats on the large island behind the server's max_seats limit ([01227d8](https://github.com/vgerber/settler-island/commit/01227d8652da2a1300dd5e95ff2a746b736bf015))
* Count the bots of each lobby in the lobby list ([8795346](https://github.com/vgerber/settler-island/commit/8795346f8ca777121faf02bc716673c2d4d1783b))
* Deal dice from a shuffled deck of the 36 results when even dice is on ([f2ebd32](https://github.com/vgerber/settler-island/commit/f2ebd32403a601d1d1f8a81ec92ad56c1cfe7905))
* Default release desktop builds to the public server ([071cb72](https://github.com/vgerber/settler-island/commit/071cb72269dbc980ae8dfe055fce7f0459bb0315))
* Describe each board size as a layout and generate a large island for five and six seats ([0f76436](https://github.com/vgerber/settler-island/commit/0f76436f30fe7f2a125c4bf35b02a89e97124ed6))
* Draw lock, bot and chevron icons in the HUD icon style ([9399048](https://github.com/vgerber/settler-island/commit/93990487d5afce48cad19375818d21d49e056d2b))
* Let the heuristic bot value port corners while the harbour master is open ([6d83707](https://github.com/vgerber/settler-island/commit/6d83707bee8e977ee19cae5f122847f2c8a73ea8))
* Pair turns for five and six seats with the partner's build turn ([46295a2](https://github.com/vgerber/settler-island/commit/46295a283db39b48f7e2b1f71b33d69013255728))
* Put the rule switches behind a collapsed More rules row in the create form ([e382902](https://github.com/vgerber/settler-island/commit/e382902c7e36397fed10907098da39ddb2bb7863))
* Show errors as inline join messages and an app-themed notice with plain wording ([2624842](https://github.com/vgerber/settler-island/commit/2624842dab0adccf4d54059321af747ad7aa7fc9))
* Show lobbies in an expandable table with the create form behind a New lobby button ([a8d3593](https://github.com/vgerber/settler-island/commit/a8d35937f648f6b69cb05b65775dc5437a568453))
* Sign in on the desktop builds through the system browser and a loopback redirect ([d327090](https://github.com/vgerber/settler-island/commit/d3270907efa1779bf98a5ee5183a91362a94a198))
* Time the partner's build turn, skip an away partner's and restore it after a restart ([16a9722](https://github.com/vgerber/settler-island/commit/16a97222463effc97a47543d441cd21e5aadab0d))
* Warn the last human that leaving ends the game for everyone ([ce69b5c](https://github.com/vgerber/settler-island/commit/ce69b5c930221e10cd011ce7f3464d94e831b8cf))


### Bug Fixes

* Draw the lobby lock and bot icons in the text colour only ([67f0fb8](https://github.com/vgerber/settler-island/commit/67f0fb8daaa031bece9b87a267a8d4b636aa880e))
* End a game at once when its last human leaves on purpose ([c27bfd9](https://github.com/vgerber/settler-island/commit/c27bfd9a16ac31a0fea159ff1158bb5a2d6f1a3d))
* Keep the seeded lobby guests alive past the server's idle timeout ([51c2a5e](https://github.com/vgerber/settler-island/commit/51c2a5e7ca4150d26b015c39226689ad4c76fe05))
* Name the offered seat limit in the Godot tests that cannot load the lobby screen class ([ebea979](https://github.com/vgerber/settler-island/commit/ebea979dda35f9726cc65de5be1a20c8f6f9d181))
* Restore sabotaged files with a fresh mtime so cargo rebuilds them ([2ff99ef](https://github.com/vgerber/settler-island/commit/2ff99efaf602d8c0f3f6ac0e27d3378789995d92))
* Save each sabotaged file once so several patches on one file restore cleanly ([69de4c2](https://github.com/vgerber/settler-island/commit/69de4c2a912d32a79c33d609d145754009a5ff4d))


### Refactoring

* Build the board topology from row lengths instead of a radius ([970f07b](https://github.com/vgerber/settler-island/commit/970f07b3b5070070ef1267d9816c5ca102dca914))
* Widen board ids to u16 and track longest-road edges in a board-sized EdgeSet ([bfbc190](https://github.com/vgerber/settler-island/commit/bfbc190d0e2fbf831186d1296bede91fe6a7e2f6))


### Documentation

* Align the expansion plans with the published rules and keep only open naming and colour decisions ([24a82fe](https://github.com/vgerber/settler-island/commit/24a82fee8b99f80e840a552384fb360d72c4d182))
* Correct the large island's edge count in the expansion plans ([9f33ac3](https://github.com/vgerber/settler-island/commit/9f33ac35ee79a6a5385b98d07745413c3afe0271))
* Name the seafaring rules generically in the ships plan ([7e3381c](https://github.com/vgerber/settler-island/commit/7e3381c0f2614b57e82a40b1b030d828fced0d61))
* Plan five and six player games with a larger island and a build window ([0c781c2](https://github.com/vgerber/settler-island/commit/0c781c23147dbbcf02be859ead45b21b0214fd36))
* Plan ships and islands, tide and watchfires, and a roadmap for the three expansions ([4995891](https://github.com/vgerber/settler-island/commit/4995891a572aa50cfe49dd08bd60b0cf297623f6))
* Record the default decisions for the expansions ([81667d7](https://github.com/vgerber/settler-island/commit/81667d7bea62a1188591763c57879dccd81b24cf))


### Tests

* Benchmark rule options over 2000 bot games so noise stays under the threshold ([ce6f34a](https://github.com/vgerber/settler-island/commit/ce6f34a3354cc68d039385c22d93f2b1017c1c25))
* Cover the build turn and benchmark heuristic games at five and six seats ([a02c25a](https://github.com/vgerber/settler-island/commit/a02c25ab97f4169a9efb0989633ee20985f713af))
* Digest only board, deck, bank and RNG in the small-board golden test ([f4e5f28](https://github.com/vgerber/settler-island/commit/f4e5f2820f2ebf2a1964d5fa5428f581a46fee77))
* Pin today's small boards with golden digests and a rules-version-2 record fixture ([08ccedb](https://github.com/vgerber/settler-island/commit/08ccedb2abda4542ecbaaa115e6cd379bd181544))


### CI

* Cut releases with release-please and attach versioned builds, image tarballs and checksums ([bbeb412](https://github.com/vgerber/settler-island/commit/bbeb4128e741829b5bc553977275ba316389f031))


### Miscellaneous

* Add a tool that seeds a local server with varied lobbies ([56e717f](https://github.com/vgerber/settler-island/commit/56e717fa7656f166ce96e36e143f31c4dcda16a0))
* Allow the loopback redirect of desktop sign-in in the Keycloak clients ([a747608](https://github.com/vgerber/settler-island/commit/a747608fb9cfe129a7723e4ddad99e573926eb89))
