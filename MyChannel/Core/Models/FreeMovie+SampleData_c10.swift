import Foundation

extension FreeMovie {
    // MARK: Chunk 10 — Blockbuster catalog (App Review safe)
    // TMDB poster art + official YouTube trailers. Full film playback stays behind
    // `AppConfig.Features.enableThirdPartyCatalog`.
    static let _smc10: [FreeMovie] = blockbusterCatalogEntries

    private static let blockbusterCatalogEntries: [FreeMovie] = [
        blockbuster("oppenheimer-2023", title: "Oppenheimer", trailerID: "uYPbbksJxIg", year: 2023, runtime: 180, genres: [.drama, .thriller], rating: "R", imdb: 8.3, overview: "The story of American scientist J. Robert Oppenheimer and his role in the development of the atomic bomb.", director: "Christopher Nolan", cast: ["Cillian Murphy", "Emily Blunt", "Matt Damon"]),
        blockbuster("barbie-2023", title: "Barbie", trailerID: "pBk4NYhWNMM", year: 2023, runtime: 114, genres: [.comedy, .adventure, .family], rating: "PG-13", imdb: 6.9, overview: "Barbie and Ken have the time of their lives in the colorful, seemingly perfect world of Barbie Land.", director: "Greta Gerwig", cast: ["Margot Robbie", "Ryan Gosling", "America Ferrera"]),
        blockbuster("top-gun-maverick-2022", title: "Top Gun: Maverick", trailerID: "qSqVVswa420", year: 2022, runtime: 131, genres: [.action, .drama], rating: "PG-13", imdb: 8.3, overview: "After thirty years, Maverick is still pushing the envelope as a top naval aviator.", director: "Joseph Kosinski", cast: ["Tom Cruise", "Miles Teller", "Jennifer Connelly"]),
        blockbuster("avatar-way-of-water-2022", title: "Avatar: The Way of Water", trailerID: "d9MyW72ELq0", year: 2022, runtime: 192, genres: [.scifi, .action, .adventure], rating: "PG-13", imdb: 7.6, overview: "Jake Sully and Neytiri have formed a family and are doing everything to stay together on Pandora.", director: "James Cameron", cast: ["Sam Worthington", "Zoe Saldaña", "Sigourney Weaver"]),
        blockbuster("the-batman-2022", title: "The Batman", trailerID: "mqqft2x_Aa4", year: 2022, runtime: 176, genres: [.action, .crime, .thriller], rating: "PG-13", imdb: 7.8, overview: "When a sadistic serial killer begins murdering key political figures in Gotham, Batman uncovers corruption.", director: "Matt Reeves", cast: ["Robert Pattinson", "Zoë Kravitz", "Paul Dano"]),
        blockbuster("wakanda-forever-2022", title: "Black Panther: Wakanda Forever", trailerID: "_Z3QKkl1WyM", year: 2022, runtime: 161, genres: [.action, .adventure, .drama], rating: "PG-13", imdb: 6.7, overview: "The people of Wakanda fight to protect their nation in the wake of King T'Challa's death.", director: "Ryan Coogler", cast: ["Letitia Wright", "Lupita Nyong'o", "Danai Gurira"]),
        blockbuster("everything-everywhere-2022", title: "Everything Everywhere All at Once", trailerID: "wxN1T1uxQ2g", year: 2022, runtime: 139, genres: [.action, .scifi, .comedy], rating: "R", imdb: 7.8, overview: "A middle-aged Chinese immigrant is swept up in an insane adventure across the multiverse.", director: "Daniel Kwan", cast: ["Michelle Yeoh", "Stephanie Hsu", "Ke Huy Quan"]),
        blockbuster("super-mario-bros-2023", title: "The Super Mario Bros. Movie", trailerID: "RjNcTBXTk4I", year: 2023, runtime: 92, genres: [.animation, .family, .adventure], rating: "PG", imdb: 7.0, overview: "Brooklyn plumbers Mario and Luigi are transported into the magical Mushroom Kingdom.", director: "Aaron Horvath", cast: ["Chris Pratt", "Anya Taylor-Joy", "Charlie Day"]),
        blockbuster("dune-2021", title: "Dune", trailerID: "n9xhJrPXop4", year: 2021, runtime: 155, genres: [.scifi, .adventure, .drama], rating: "PG-13", imdb: 8.0, overview: "Paul Atreides leads a rebellion to restore his family's honor on the desert planet Arrakis.", director: "Denis Villeneuve", cast: ["Timothée Chalamet", "Zendaya", "Rebecca Ferguson"]),
        blockbuster("joker-2019", title: "Joker", trailerID: "zAGVQLHvwOY", year: 2019, runtime: 122, genres: [.crime, .drama, .thriller], rating: "R", imdb: 8.4, overview: "A failed comedian descends into madness and becomes a criminal mastermind in Gotham City.", director: "Todd Phillips", cast: ["Joaquin Phoenix", "Robert De Niro", "Zazie Beetz"]),
        blockbuster("avengers-endgame-2019", title: "Avengers: Endgame", trailerID: "TcMBFSGVi1c", year: 2019, runtime: 181, genres: [.action, .scifi, .adventure], rating: "PG-13", imdb: 8.4, overview: "The Avengers assemble once more to undo Thanos's snap and restore the universe.", director: "Anthony Russo", cast: ["Robert Downey Jr.", "Chris Evans", "Scarlett Johansson"]),
        blockbuster("avengers-infinity-war-2018", title: "Avengers: Infinity War", trailerID: "6ZfuNTqbHE8", year: 2018, runtime: 149, genres: [.action, .scifi, .adventure], rating: "PG-13", imdb: 8.4, overview: "The Avengers and their allies must stop Thanos from collecting the Infinity Stones.", director: "Anthony Russo", cast: ["Robert Downey Jr.", "Chris Hemsworth", "Mark Ruffalo"]),
        blockbuster("rise-of-skywalker-2019", title: "Star Wars: The Rise of Skywalker", trailerID: "8Qn_spdM5Zg", year: 2019, runtime: 142, genres: [.scifi, .action, .adventure], rating: "PG-13", imdb: 6.5, overview: "The surviving Resistance faces the First Order once more in the final chapter of the Skywalker saga.", director: "J.J. Abrams", cast: ["Daisy Ridley", "Adam Driver", "John Boyega"]),
        blockbuster("inception-2010", title: "Inception", trailerID: "YoHD9XEInc0", year: 2010, runtime: 148, genres: [.scifi, .action, .thriller], rating: "PG-13", imdb: 8.8, overview: "A thief who steals secrets through dreams is offered a chance to plant an idea instead.", director: "Christopher Nolan", cast: ["Leonardo DiCaprio", "Joseph Gordon-Levitt", "Elliot Page"]),
        blockbuster("interstellar-2014", title: "Interstellar", trailerID: "zSWdZVtXT7E", year: 2014, runtime: 169, genres: [.scifi, .drama, .adventure], rating: "PG-13", imdb: 8.7, overview: "Explorers travel through a wormhole in space in an attempt to ensure humanity's survival.", director: "Christopher Nolan", cast: ["Matthew McConaughey", "Anne Hathaway", "Jessica Chastain"]),
        blockbuster("mad-max-fury-road-2015", title: "Mad Max: Fury Road", trailerID: "hEJnMQG9ev8", year: 2015, runtime: 120, genres: [.action, .scifi, .adventure], rating: "R", imdb: 8.1, overview: "Max joins forces with Furiosa to flee a cult leader and his army across the Wasteland.", director: "George Miller", cast: ["Tom Hardy", "Charlize Theron", "Nicholas Hoult"]),
        blockbuster("the-matrix-1999", title: "The Matrix", trailerID: "vKQi3bBA1y8", year: 1999, runtime: 136, genres: [.scifi, .action], rating: "R", imdb: 8.7, overview: "A computer hacker learns about the true nature of reality and his role in the war against machines.", director: "Lana Wachowski", cast: ["Keanu Reeves", "Laurence Fishburne", "Carrie-Anne Moss"]),
        blockbuster("black-phone-2022", title: "The Black Phone", trailerID: "3eGP6im8AZA", year: 2022, runtime: 103, genres: [.horror, .thriller], rating: "R", imdb: 6.9, overview: "A kidnapped boy uses a disconnected phone to hear the voices of the killer's previous victims.", director: "Scott Derrickson", cast: ["Mason Thames", "Ethan Hawke", "Madeleine McGraw"]),
        blockbuster("wall-e-2008", title: "WALL·E", trailerID: "alIq_wG9FNk", year: 2008, runtime: 98, genres: [.animation, .family, .scifi], rating: "G", imdb: 8.4, overview: "A lonely waste-collecting robot leaves Earth to follow his true love across the galaxy.", director: "Andrew Stanton", cast: ["Ben Burtt", "Elissa Knight", "Jeff Garlin"]),
        blockbuster("shawshank-1994", title: "The Shawshank Redemption", trailerID: "6hB3S9bIaco", year: 1994, runtime: 142, genres: [.drama], rating: "R", imdb: 9.3, overview: "Two imprisoned men bond over a number of years, finding solace and eventual redemption.", director: "Frank Darabont", cast: ["Tim Robbins", "Morgan Freeman", "Bob Gunton"]),
        blockbuster("enola-holmes-2020", title: "Enola Holmes", trailerID: "1d0Zf9sXlHk", year: 2020, runtime: 123, genres: [.adventure, .mystery, .family], rating: "PG-13", imdb: 6.6, overview: "Sherlock Holmes's teen sister lands her first case when her mother vanishes.", director: "Harry Bradbeer", cast: ["Millie Bobby Brown", "Henry Cavill", "Sam Claflin"]),
        blockbuster("spider-man-no-way-home-2021", title: "Spider-Man: No Way Home", trailerID: "JfVOs4VSpmY", year: 2021, runtime: 148, genres: [.action, .adventure, .scifi], rating: "PG-13", imdb: 8.2, overview: "Peter Parker asks Doctor Strange for help when his identity is revealed to the world.", director: "Jon Watts", cast: ["Tom Holland", "Zendaya", "Benedict Cumberbatch"]),
        blockbuster("john-wick-4-2023", title: "John Wick: Chapter 4", trailerID: "yjRJqJX_YTk", year: 2023, runtime: 169, genres: [.action, .thriller], rating: "R", imdb: 7.7, overview: "John Wick uncovers a path to defeating the High Table, but at a staggering personal cost.", director: "Chad Stahelski", cast: ["Keanu Reeves", "Donnie Yen", "Bill Skarsgård"]),
        blockbuster("tenet-2020", title: "Tenet", trailerID: "L3pk_TBkihE", year: 2020, runtime: 150, genres: [.action, .scifi, .thriller], rating: "PG-13", imdb: 7.3, overview: "A secret agent is armed only with the word Tenet as he fights to prevent World War III.", director: "Christopher Nolan", cast: ["John David Washington", "Robert Pattinson", "Elizabeth Debicki"]),
        blockbuster("gladiator-2000", title: "Gladiator", trailerID: "P5ieIbInFpg", year: 2000, runtime: 155, genres: [.action, .drama], rating: "R", imdb: 8.5, overview: "A Roman general seeks vengeance against the corrupt emperor who murdered his family.", director: "Ridley Scott", cast: ["Russell Crowe", "Joaquin Phoenix", "Connie Nielsen"]),
        blockbuster("lord-of-the-rings-fellowship-2001", title: "The Lord of the Rings: The Fellowship of the Ring", trailerID: "_nZdmwYGYxg", year: 2001, runtime: 178, genres: [.fantasy, .adventure, .action], rating: "PG-13", imdb: 8.9, overview: "A hobbit and eight companions set out on a journey to destroy the powerful One Ring.", director: "Peter Jackson", cast: ["Elijah Wood", "Ian McKellen", "Viggo Mortensen"]),
        blockbuster("harry-potter-sorcerer-2001", title: "Harry Potter and the Sorcerer's Stone", trailerID: "VyHV0BRtdxo", year: 2001, runtime: 152, genres: [.fantasy, .family, .adventure], rating: "PG", imdb: 7.7, overview: "An orphaned boy discovers he is a wizard on his 11th birthday and attends Hogwarts.", director: "Chris Columbus", cast: ["Daniel Radcliffe", "Rupert Grint", "Emma Watson"]),
        blockbuster("parasite-2019", title: "Parasite", trailerID: "5xH0Hvmoe8o", year: 2019, runtime: 132, genres: [.drama, .thriller], rating: "R", imdb: 8.5, overview: "Greed and class discrimination threaten the symbiotic relationship between two families.", director: "Bong Joon-ho", cast: ["Song Kang-ho", "Lee Sun-kyun", "Cho Yeo-jeong"]),
        blockbuster("get-out-2017", title: "Get Out", trailerID: "DszfhCtW85Q", year: 2017, runtime: 104, genres: [.horror, .thriller, .mystery], rating: "R", imdb: 7.8, overview: "A young man uncovers a disturbing secret when he meets his girlfriend's family.", director: "Jordan Peele", cast: ["Daniel Kaluuya", "Allison Williams", "Catherine Keener"]),
        blockbuster("a-quiet-place-2018", title: "A Quiet Place", trailerID: "WR7cc5t7tv0", year: 2018, runtime: 90, genres: [.horror, .drama], rating: "PG-13", imdb: 7.5, overview: "A family must live in silence to hide from creatures that hunt by sound.", director: "John Krasinski", cast: ["Emily Blunt", "John Krasinski", "Millicent Simmonds"]),
        blockbuster("the-conjuring-2013", title: "The Conjuring", trailerID: "ejMMg0lnl1Q", year: 2013, runtime: 112, genres: [.horror, .thriller], rating: "R", imdb: 7.5, overview: "Paranormal investigators Ed and Lorraine Warren work to help a family terrorized by spirits.", director: "James Wan", cast: ["Patrick Wilson", "Vera Farmiga", "Lili Taylor"]),
        blockbuster("jurassic-park-1993", title: "Jurassic Park", trailerID: "QWBKEmWWL38", year: 1993, runtime: 127, genres: [.scifi, .adventure, .action], rating: "PG-13", imdb: 8.2, overview: "A theme park of cloned dinosaurs descends into chaos when security systems fail.", director: "Steven Spielberg", cast: ["Sam Neill", "Laura Dern", "Jeff Goldblum"]),
        blockbuster("blade-runner-2049-2017", title: "Blade Runner 2049", trailerID: "gCcxY7zTXs4", year: 2017, runtime: 164, genres: [.scifi, .drama, .thriller], rating: "R", imdb: 8.0, overview: "Young Blade Runner K's discovery leads him on a quest to find Rick Deckard.", director: "Denis Villeneuve", cast: ["Ryan Gosling", "Harrison Ford", "Ana de Armas"]),
        blockbuster("la-la-land-2016", title: "La La Land", trailerID: "0pdLf4YCpnE", year: 2016, runtime: 128, genres: [.romance, .drama, .comedy], rating: "PG-13", imdb: 8.0, overview: "A jazz pianist and an aspiring actress fall in love while pursuing their dreams in Los Angeles.", director: "Damien Chazelle", cast: ["Ryan Gosling", "Emma Stone", "John Legend"]),
        blockbuster("fight-club-1999", title: "Fight Club", trailerID: "SUXWAEX2jlg", year: 1999, runtime: 139, genres: [.drama, .thriller], rating: "R", imdb: 8.8, overview: "An insomniac office worker and a soapmaker form an underground fight club.", director: "David Fincher", cast: ["Brad Pitt", "Edward Norton", "Helena Bonham Carter"]),
        blockbuster("pulp-fiction-1994", title: "Pulp Fiction", trailerID: "s7Ed2aGuLPY", year: 1994, runtime: 154, genres: [.crime, .drama], rating: "R", imdb: 8.9, overview: "Interconnected stories of hitmen, a boxer, and gangsters in Los Angeles.", director: "Quentin Tarantino", cast: ["John Travolta", "Uma Thurman", "Samuel L. Jackson"]),
        blockbuster("the-godfather-1972", title: "The Godfather", trailerID: "uaUSpcq5iZo", year: 1972, runtime: 175, genres: [.crime, .drama], rating: "R", imdb: 9.2, overview: "The aging patriarch of an organized crime dynasty transfers control to his reluctant son.", director: "Francis Ford Coppola", cast: ["Marlon Brando", "Al Pacino", "James Caan"]),
        blockbuster("forrest-gump-1994", title: "Forrest Gump", trailerID: "bLvqoHBpttg", year: 1994, runtime: 142, genres: [.drama, .romance], rating: "PG-13", imdb: 8.8, overview: "The presidencies of Kennedy and Johnson through the eyes of an Alabama man with a kind heart.", director: "Robert Zemeckis", cast: ["Tom Hanks", "Robin Wright", "Gary Sinise"]),
        blockbuster("goodfellas-1990", title: "Goodfellas", trailerID: "2ilz2_jWa9Q", year: 1990, runtime: 146, genres: [.crime, .drama], rating: "R", imdb: 8.7, overview: "The story of Henry Hill and his life in the mob from 1955 to 1980.", director: "Martin Scorsese", cast: ["Robert De Niro", "Ray Liotta", "Joe Pesci"])
    ]

    /// Official TMDB poster/backdrop paths (w500 / w1280) — same art as IMDb cards.
    private static let blockbusterTMDBArt: [String: (poster: String, backdrop: String)] = [
        "oppenheimer-2023": ("/8Gxv8gSFCU0XGDykEGv7zR1n2ua.jpg", "/neeNHeXjMF5fXoCJRsOmkNGC7q.jpg"),
        "barbie-2023": ("/iuFNMS8U5cb6xfzi51Dbkovj7vM.jpg", "/1esAE8sLJRWWFsLLeh5r3g2WanI.jpg"),
        "top-gun-maverick-2022": ("/n0YuM4f5lvGAP6MAW2kBIzugXnc.jpg", "/AaV1YIdWKnjAIAOe8UUKBFm327v.jpg"),
        "avatar-way-of-water-2022": ("/t6HIqrRAclMCA60NsSmeqe9RmNV.jpg", "/8rpDcsfLJypbO6vREc0547VKqEv.jpg"),
        "the-batman-2022": ("/74xTEgt7R36Fpooo50r9T25onhq.jpg", "/rvtdN5XkWAfGX6xDuPL6yYS2seK.jpg"),
        "wakanda-forever-2022": ("/sv1xJUazXeYqALzczSZ3O6nkH75.jpg", "/83H0C66AcvkwpG2738VCTHMY9uv.jpg"),
        "everything-everywhere-2022": ("/u68AjlvlutfEIcpmbYpKcdi09ut.jpg", "/fIwiFha3WPu5nHkBeMQ4GzEk0Hv.jpg"),
        "super-mario-bros-2023": ("/qNBAXBIQlnOThrVvA6mA2B5ggV6.jpg", "/9n2tJBplPbgR2ca05hS5CKXwP2c.jpg"),
        "dune-2021": ("/v1tRXZ4JtD2Iv6fjkPvT4GiwslV.jpg", "/xS0g3s4blsiPmtpjjb7chFjI1ip.jpg"),
        "joker-2019": ("/udDclJoHjfjb8Ekgsd4FDteOkCU.jpg", "/rlay2M5QYvi6igbGcFjq8jxeusY.jpg"),
        "avengers-endgame-2019": ("/jtDv3lCnST0fZRvdYFwR5CVwK2x.jpg", "/7RyHsO4yDXtBv1zUU3mTpHeQ0d5.jpg"),
        "avengers-infinity-war-2018": ("/7WsyChQLEftFiDOVTGkv3hFpyyt.jpg", "/mDfJG3LC3Dqb67AZ52x3Z0jU0uB.jpg"),
        "rise-of-skywalker-2019": ("/db32LaOibwEliAmSL2jjDF6oDdj.jpg", "/auJKGst3vXpJozHZh4nMFs0xWIU.jpg"),
        "inception-2010": ("/ljsZTbVsrQSqZgWeep2B1QiDKuh.jpg", "/8ZTVqvKDQ8emSGUEMjsS4yHAwrp.jpg"),
        "interstellar-2014": ("/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg", "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg"),
        "mad-max-fury-road-2015": ("/ulcAi4dKpAjHwYGS08vNyx9H6I9.jpg", "/uT895WNwm0aIJRtGizcQhrejWUo.jpg"),
        "the-matrix-1999": ("/dXNAPwY7VrqMAo51EKhhCJfaGb5.jpg", "/tlm8UkiQsitc8rSuIAscQDCnP8d.jpg"),
        "black-phone-2022": ("/p9ZUzCyy9wRTDuuQexkQ78R2BgF.jpg", "/AfvIjhDu9p64jKcmohS4hsPG95Q.jpg"),
        "wall-e-2008": ("/hbhFnRzzg6ZDmm8YAmxBnQpQIPh.jpg", "/nYs4ZwnJBK4AgljhvzwNz7fpr3E.jpg"),
        "shawshank-1994": ("/9cqNxx0GxF0bflZmeSMuL5tnGzr.jpg", "/v8xVDqt8uCul3c3mgx4VpGCwxJC.jpg"),
        "enola-holmes-2020": ("/riYInlsq2kf1AWoGm80JQW5dLKp.jpg", "/kMe4TKMDNXTKptQPAdOF0oZHq3V.jpg"),
        "spider-man-no-way-home-2021": ("/1g0dhYtq4irTY1GPXvft6k4YLjm.jpg", "/iQFcwSGbZXMkeyKrxbPnwnRo5fl.jpg"),
        "john-wick-4-2023": ("/vZloFAK7NmvMGKE7VkF5UHaz0I.jpg", "/7I6VUdPj6tQECNHdviJkUHD2u89.jpg"),
        "tenet-2020": ("/rrKH3VhHssGTCfPuaEQkxvEoElv.jpg", "/mQOUyqDybTqxl73hO5LujCZsM1o.jpg"),
        "gladiator-2000": ("/aDb548BOkFfI4nFm0kx8A3Ezh7H.jpg", "/hND7xAaxxBgaIspp9iMsaEXOSTz.jpg"),
        "lord-of-the-rings-fellowship-2001": ("/6oom5QYQ2yQTMJIbnvbkBL9cHo6.jpg", "/oiwc338EoBgS4sEI2ixAny4KQKg.jpg"),
        "harry-potter-sorcerer-2001": ("/wuMc08IPKEatf9rnMNXvIDxqP4W.jpg", "/lvOLivVeX3DVVcwfVkxKf0R22D8.jpg"),
        "parasite-2019": ("/7IiTTgloJzvGI1TAYymCfbfl3vT.jpg", "/hiKmpZMGZsrkA3cdce8a7Dpos1j.jpg"),
        "get-out-2017": ("/tFXcEccSQMf3lfhfXKSU9iRBpa3.jpg", "/bBQHALHRAaaORlPNXv7fNcRXYdx.jpg"),
        "a-quiet-place-2018": ("/nAU74GmpUk7t5iklEp3bufwDq4n.jpg", "/nHRUtBwFNnNN70vcQ7lAsjc2T6S.jpg"),
        "the-conjuring-2013": ("/wVYREutTvI2tmxr6ujrHT704wGF.jpg", "/ecKQlAEG95k62SMGhvX83oEqANK.jpg"),
        "jurassic-park-1993": ("/oU7Oq2kFAAlGqbU4VoAE36g4hoI.jpg", "/yDouuYvRwt1Z8oAyi2ZplngPDrZ.jpg"),
        "blade-runner-2049-2017": ("/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg", "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg"),
        "la-la-land-2016": ("/uDO8zWDhfWwoFdKS4fzkUJt0Rf0.jpg", "/nlPCdZlHtRNcF6C9hzUH4ebmV1w.jpg"),
        "fight-club-1999": ("/jSziioSwPVrOy9Yow3XhWIBDjq1.jpg", "/c6OLXfKAk5BKeR6broC8pYiCquX.jpg"),
        "pulp-fiction-1994": ("/vQWk5YBFWF4bZaofAbv0tShwBvQ.jpg", "/suaEOtk1N1sgg2MTM7oZd2cfVp3.jpg"),
        "the-godfather-1972": ("/3bhkrj58Vtu7enYsRolD1fZdja1.jpg", "/tSPT36ZKlP2WVHJLM4cQPLSzv3b.jpg"),
        "forrest-gump-1994": ("/Cw4hIUIAmSYfK9QfaUW5igp9La.jpg", "/66Kn4XWhkuPkJxOJyPEx4U2CUfN.jpg"),
        "goodfellas-1990": ("/9OkCLM73MIU2CrKZbqiT8Ln1wY2.jpg", "/6qgSKYgkHLL0vAVbsqRfo8KmZgL.jpg")
    ]

    private static func blockbuster(
        _ slug: String,
        title: String,
        trailerID: String,
        year: Int,
        runtime: Int,
        genres: [MovieGenre],
        rating: String,
        imdb: Double,
        overview: String,
        director: String,
        cast: [String]
    ) -> FreeMovie {
        let watch = "https://www.youtube.com/watch?v=\(trailerID)"
        let ytPoster = "https://i.ytimg.com/vi/\(trailerID)/hqdefault.jpg"
        let ytBackdrop = "https://i.ytimg.com/vi/\(trailerID)/maxresdefault.jpg"
        let art = blockbusterTMDBArt[slug]
        let poster = art.map { "https://image.tmdb.org/t/p/w500\($0.poster)" } ?? ytPoster
        let backdrop = art.map { "https://image.tmdb.org/t/p/w1280\($0.backdrop)" } ?? ytBackdrop
        return FreeMovie(
            id: "yt-\(slug)",
            title: title,
            posterURL: poster,
            backdropURL: backdrop,
            overview: overview,
            releaseDate: "\(year)-06-01",
            runtime: runtime,
            genre: genres,
            rating: rating,
            imdbRating: imdb,
            streamingSource: .youtube,
            streamURL: watch,
            trailerURL: watch,
            cast: cast,
            director: director,
            year: year,
            language: "English",
            country: "US",
            isAvailable: true
        )
    }
}