// Words the iPhone's dictionary gets wrong: slang to leave alone, and common
// misspellings that are always safe to fix.

import Foundation

enum KnownWords {
    static let slang: Set<String> = set("""
        abt acc af afk aight aint alr ama asap asf atm atp aura ayo b4 bae bbg bby bc bday bestie bet bff bffr bfr bihh bougie bouta bro
        broski bruh bruv brb bsf btw bussin cap cba chillin clutch convo cringe cuh cuz cya dang deadass def deffo delulu dm dms doin dope
        dw dwbi edgy eta ez fam fasho fax fb ff finna fomo fr frfr fs ft ftw fwb fwm fwu fye fyi fyp gc gf gg ggs gimme glhf gm gn gng goat goated
        goin gonna gotchu gotta gr8 grwm gtg gyat gyatt haha hahaha hahahaha hbd hbu hella hmm hmu hru icl icymi idc idek idgaf idk idkw idts idw iirc ijbol ik ikr ily
        ilysm imao imho imma imo innit irl istg iykyk jk jkjk js jus k kinda kk kms kys l8r lemme lfg lil lk lmao lmaoo lmfao lmk lol lolol
        lowk lowkey highkey highk ltr luv lwk lyk lysm mb mfs mhm mid mk mms msg mwah naur nah nahh nbd ngl nm nocap noob np nsfw nun nvm obv obvi ofc og omds omfg
        omg omgg omw ong oomf ootd oml otp otw outta pfp pic pics pls plz pmo pog ppl prob probs prolly ps pullup purr qt rizz rly rn rofl roflmao rq
        sadge sayin sb sesh sheesh shi shii shoulda coulda woulda sho sigma simp skibidi skrt slaps slay smh smol smth snapped sm smb sry stfu sum1 sus sussy
        tb tba tbd tbf tbh tbt tea tf tfw tg thicc tho thot thru thx tldr tm tmi tmr tmrw tn totes tryna ts ttyl tweakin twin ty tyfys tyia tysm tyt
        u uk unc ur urself v vibe vibes vibin vro w wassup wat wbu wdym wdyt whatcha whatevs whatsup whippin wifey wilding wit wsg wsp wtf wth wtv wya wyd wydm wym wyo xd xoxo
        ya yall yas yass yea yeah yeahh yeet yep yessir yessirr yh ykwim ykw yk yo yolo yoo yooo yuh yup yupp yw zaddy
        ahh ahhh apush ap boi bois chopped cheugy cookin crashout dawg dawgs dtb gass gassed glazer glazing goofyahh gurl homie homies huzz icky insta
        finsta lockin looksmaxxing mewing mogged mogging nepo onfr opp opps periodt psat simping situationship snatched stan stans tuff tyvm venmo
        whtvr wtvr wtw yapper yappin yapping zelle
        """)

    /// Names one slip away from an ordinary word. Your contacts are added to these.
    static let names: Set<String> = set("""
        chuka goran manish parth shota yaretzi
        aayan amari anand anay anya arnav aryan asha ayaan chinedu devin emeka hari hina jaya kaden karan kiran leela manav mina nisha nita pooja
        quang rayan reena rina rishi ritika rohan rohit sana shaan sonia sunita tariq tarun tunde tyrell varsha veena vinay zara zihan
        """)

    static let datesWithCapitals: Set<String> = set("""
        monday tuesday wednesday thursday friday saturday sunday january february april june july august september october november december
        christmas halloween thanksgiving easter english spanish french american america
        """)

    /// "found:meant". Only spellings that aren't a word, a name or slang.
    static let misspellings: [String: String] = {
        var fixes: [String: String] = [:]
        for pair in """
            teh:the hte:the tge:the rhe:the thw:the tje:the adn:and anf:and yoi:you yiu:you yuo:you
            thst:that taht:that tht:that waht:what whst:what wuth:with wiht:with witg:with jsut:just juat:just fot:for gof:of
            hvae:have haev:have ahve:have tehy:they thay:they thye:they thsi:this tihs:this wprk:work wrok:work
            knwo:know konw:know liek:like lkie:like wnat:want watn:want nto:not cna:can owrk:work smae:same mroe:more godo:good
            becuase:because becasue:because beacuse:because becouse:because becaus:because pleae:please plase:please pelase:please
            abotu:about baout:about agian:again agin:again alwasy:always alwyas:always thnaks:thanks tahnks:thanks thansk:thanks
            peopel:people poeple:people peolpe:people shoudl:should shuold:should woudl:would wuold:would coudl:could cuold:could
            thier:their theri:their freind:friend freinds:friends frined:friend wierd:weird recieve:receive recieved:received beleive:believe belive:believe
            acheive:achieve accross:across adress:address alot:a_lot allready:already amatuer:amateur apparantly:apparently appearence:appearance
            arguement:argument basicly:basically begining:beginning buisness:business bussiness:business calender:calendar catagory:category
            cemetary:cemetery collegue:colleague comming:coming commitee:committee completly:completely concious:conscious
            congradulations:congratulations definately:definitely definitly:definitely definetly:definitely defiantely:definitely
            dissapear:disappear dissapoint:disappoint dissapointed:disappointed embarass:embarrass embarassing:embarrassing enviroment:environment
            existance:existence experiance:experience familar:familiar finaly:finally foriegn:foreign fourty:forty foward:forward
            goverment:government garantee:guarantee gaurd:guard happend:happened harrass:harass immediatly:immediately independant:independent
            intresting:interesting knowlege:knowledge libary:library lisence:license maintainance:maintenance
            neccessary:necessary necesary:necessary neice:niece noticable:noticeable occassion:occasion occured:occurred occuring:occurring
            oppurtunity:opportunity opertunity:opportunity persue:pursue posession:possession prefered:preferred probaly:probably probly:probably
            pronounciation:pronunciation publically:publicly realy:really reccomend:recommend recomend:recommend refered:referred
            religous:religious remeber:remember rember:remember resturant:restaurant restaraunt:restaurant restaurnat:restaurant rythm:rhythm
            seperate:separate shedule:schedule similiar:similar sincerly:sincerely speach:speech succesful:successful succesfully:successfully
            suprise:surprise suprised:surprised tommorow:tomorrow tomorow:tomorrow tommorrow:tomorrow tonigth:tonight toghether:together
            togehter:together truely:truly tyrany:tyranny unfortunatly:unfortunately untill:until usualy:usually vaccum:vacuum
            wensday:Wednesday wendesday:Wednesday wednsday:Wednesday febuary:February wich:which whcih:which writting:writing yestarday:yesterday
            helo:hello goign:going gping:going giong:going nothign:nothing somethign:something somthing:something exmaple:example
            """.split(whereSeparator: \.isWhitespace) {
            let sides = pair.split(separator: ":")
            if sides[0] != sides[1] { fixes[String(sides[0])] = sides[1].replacingOccurrences(of: "_", with: " ") }
        }
        return fixes
    }()

    private static func set(_ words: String) -> Set<String> { Set(words.split(whereSeparator: \.isWhitespace).map(String.init)) }
}
