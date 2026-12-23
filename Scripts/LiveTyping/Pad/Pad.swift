import SwiftUI
@main struct PadApp: App {
    var body:some Scene { WindowGroup { TestPage() } }
}
struct TestPage:View {
    @State var first=""
    @State var second=""
    @State var changes=0
    @State var selection:TextSelection?
    @State var initialVersion = UIPasteboard.general.changeCount
    @State var selectedAll=false
    @State var copies=0
    @FocusState var focus:Int?
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Glide Pad").font(.title.bold())
            Text("First field").font(.headline)
            TextEditor(text:$first,selection:$selection).focused($focus,equals:1).frame(height:120).overlay(RoundedRectangle(cornerRadius:10).stroke(.gray))
            Text("Second field").font(.headline)
            TextEditor(text:$second).focused($focus,equals:2).frame(height:96).overlay(RoundedRectangle(cornerRadius:10).stroke(.gray))
            Spacer()
        }.font(.title3).padding(22).autocorrectionDisabled().textInputAutocapitalization(.never)
        .onAppear { focus=1; report() }
        .onChange(of:first) { changes+=1;report() }
        .onChange(of:second) { changes+=1; report() }
        .onChange(of:selection) {
            if let selection, case let .selection(range) = selection.indices,
               !first.isEmpty, range == first.startIndex..<first.endIndex {
                selectedAll=true
            }
            report()
        }
        .onReceive(NotificationCenter.default.publisher(for:UIPasteboard.changedNotification)) { _ in
            copies = UIPasteboard.general.changeCount - initialVersion
            report()
        }
        .onChange(of:focus) {report()}
    }
    func report(){
        let tests=["blue","blue river","blue rive","שלום","שלום עולם","hello","green","hello world","sky","hello sky","hello שלום","hello שלום world","the blue bird flies above the quiet green valley.","the blue bird flies above the quiet green valley","the blue bird flies above the quiet green valley today"]
        func known(_ text:String)->String {
            let s=text.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            if s.isEmpty {return "empty"}
            if tests.contains(s) {return s}
            return tests.first(where:{$0.hasPrefix(s)}).map{_ in "prefix-\(s.count)"} ?? "other-\(s.count)"
        }
        // Never store arbitrary dictation, clipboard contents or images.
        let state:[String:Any]=["selectedAll":selectedAll,"copies":copies,"focus":focus ?? 0,"a":known(first),"b":known(second),"events":changes,"aLength":first.count,"bLength":second.count,"same":!first.isEmpty && first==second]
        try? JSONSerialization.data(withJSONObject:state).write(to:URL.cachesDirectory.appending(path:"result91.json"),options:.atomic)
    }
}
