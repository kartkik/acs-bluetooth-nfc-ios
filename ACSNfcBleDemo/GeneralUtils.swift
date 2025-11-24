//
//  GeneralUtils.swift
//  ACSNfcBleDemo
//
//  Created by 12345 on 24/11/25.
//
import Foundation

class GeneralUtils
{
    
    
   //    Print GeneralUtils.logs
    public static func log(_ items: Any..., separator: String = " ", terminator: String = "\n")
    {
        
            print(items, separator: separator, terminator: terminator)
        
    }
    
    //    Print GeneralUtils.logs
    public static func nslog(_ items: Any...)
    {
        NSLog("%@", items)

    }
}
