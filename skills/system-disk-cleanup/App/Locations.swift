import Foundation
import Darwin

struct Location:Identifiable,Equatable {
  let name:String
  let path:String
  let note:String
  var id:String {path}

  static var suggestions:[Location] {
    [
      Location(name:"Home folder",path:home,note:"Includes hidden folders and personal files"),
      Location(name:"Documents",path:home+"/Documents",note:"Documents and local exports"),
      Location(name:"Desktop",path:home+"/Desktop",note:"Files and folders on your desktop"),
      Location(name:"Movies",path:home+"/Movies",note:"Media files and video projects"),
      Location(name:"Pictures",path:home+"/Pictures",note:"Photo libraries and local images"),
      Location(name:"Music",path:home+"/Music",note:"Music libraries and downloads"),
      Location(name:"Application Support",path:home+"/Library/Application Support",note:"Includes app data outside the default scan"),
      Location(name:"OrbStack",path:home+"/Library/Group Containers/HUAQ24HBR6.dev.orbstack",note:"Virtual disks · macOS may restrict access"),
      Location(name:"Docker Desktop",path:home+"/Library/Containers/com.docker.docker",note:"Docker data · macOS may restrict access"),
      Location(name:"iPhone & iPad backups",path:home+"/Library/Application Support/MobileSync/Backup",note:"Local device backups"),
      Location(name:"Additional checkouts",path:home+"/Developer",note:"Code outside Projects"),
      Location(name:"Source code",path:home+"/src",note:"Code outside Projects"),
      Location(name:"Repositories",path:home+"/repos",note:"Code outside Projects")
    ]
  }

  static func unmeasured(_ roots:[String])->[Location] {
    suggestions.filter{entry in
      if roots.contains(where:{inside(entry.path,$0)}) {return false}
      if entry.path==home || entry.path.hasSuffix("dev.orbstack") && fm.fileExists(atPath:home+"/.orbstack") {return true}
      var info=stat()
      return lstat(entry.path,&info)==0 && info.st_mode & S_IFMT == S_IFDIR
    }
  }
}

enum DeviceLookup {
  static func label(for directory:String)->String? {
    guard parentPath(directory)==home+"/Library/Developer/CoreSimulator/Devices",UUID(uuidString:fileName(directory)) != nil else {return nil}
    let p=directory+"/device.plist"
    let fd=open(p,O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
    guard fd>=0 else {return nil}
    let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
    defer {try? handle.close()}
    var st=stat()
    guard fstat(fd,&st)==0,st.st_mode & S_IFMT==S_IFREG,st.st_flags & UInt32(SF_DATALESS)==0,st.st_size>0,st.st_size<=65536,
          let data=try? handle.read(upToCount:65536),
          let plist=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
          let device=plist["UDID"] as? String,device==fileName(directory),
          let name=plist["name"] as? String,!name.isEmpty else {return nil}
    let plain=cleanLabel(String(name.prefix(100)))
    guard let version=(plist["runtime"] as? String)?.split(separator:".").last else {return plain}
    let fields=version.split(separator:"-")
    guard let product=fields.first,fields.count>1 else {return plain}
    return plain+" · "+cleanLabel(String(product)+" "+fields.dropFirst().joined(separator:"."))
  }
}

extension LibraryIndex {
  func contextualLabel(_ row:Row,section:LensSection?,group:ReviewType?)->String {
    let label=Display.label(row)
    if section == .map || section == .tooling || section == .agents || row.kind=="linked checkout" || !row.isDirectory {return label}
    let code=row.kind=="dependencies" || row.kind=="build" || row.isPythonCache || row.isXcodeCache || ["Products","models","jobs",".model_cache","SourcePackages",".git"].contains(row.name)
    guard code else {return label}
    let project=ancestors(of:row.path).last{$0.kind=="repository" || $0.kind=="linked checkout" || parentPath($0.path)==home+"/Projects"}
    let parent=fileName(parentPath(row.path))
    let projectName:String
    if let project {projectName=project.name}
    else if let range=row.path.range(of:"/DerivedData/") {
      let first=String(row.path[range.upperBound...].split(separator:"/").first ?? "")
      let parts=first.split(separator:"-")
      projectName=(parts.last?.count ?? 0)>20 && parts.count>1 ? parts.dropLast().joined(separator:"-"):first
    } else {projectName=parent}
    guard !projectName.isEmpty,projectName != "/",projectName != row.name else {return label}
    let clean=cleanLabel(projectName)
    if group == .node || group == .pods || group == .git || group == .products || group == .sources {
      if group == .node && projectName != parent && !parent.hasPrefix(".") {return clean+" · "+cleanLabel(parent)}
      return clean
    }
    return label+" · "+clean
  }
}
